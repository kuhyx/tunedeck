"""Host configuration, injectable dependencies and the lazily built services."""

from __future__ import annotations

import contextlib
import dataclasses
import os
import threading
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from pathlib import Path
from types import ModuleType
from typing import Any

from tunedeck_core import jsonfile as _jf
from tunedeck_core import params as p
from tunedeck_core.backup import restore
from tunedeck_core.downloads import DownloadManager, Spawn, spawn_thread
from tunedeck_core.errors import YoutubeUnavailable
from tunedeck_core.http import http_download, http_get, http_post_json, http_status
from tunedeck_core.innertube import HttpPost, HttpStatus, Innertube
from tunedeck_core.latency import LatencySink, emit
from tunedeck_core.oembed import Original
from tunedeck_core.rss_store import RssStore
from tunedeck_core.rwlock import SharedExclusiveLock
from tunedeck_core.settings import SettingsStore
from tunedeck_core.sponsorblock import SponsorBlock
from tunedeck_core.ttlcache import TtlCache
from tunedeck_core.ytdlp_loader import load_ytdlp
from tunedeck_core.ytdlp_runtime import YtdlpConfig, YtdlpRuntime
from tunedeck_core.ytm_auth import make_ytmusic

HttpGet = Callable[[str, Mapping[str, str] | None], bytes]
HttpDownload = Callable[[str, Path, Callable[[float], None]], None]
# An artist page and its "more" lists are opened within seconds of each other.
ARTIST_CACHE_TTL_S = 300.0
# Original (untranslated) titles rarely change; a queue prefetches many ids.
ORIGINAL_CACHE_TTL_S = 6 * 3600.0
ORIGINAL_CACHE_ENTRIES = 512
# video_details answers (one full yt-dlp extraction each), per video id.
DETAILS_CACHE_TTL_S = 6 * 3600.0
DETAILS_CACHE_ENTRIES = 1024


def spawn_lookup(fn: Callable[[], None]) -> None:
    """Default executor for short side lookups (one daemon thread each)."""
    threading.Thread(target=fn, name="tunedeck-lookup", daemon=True).start()


@dataclass(frozen=True)
class Deps:
    """Everything that touches the outside world; tests swap these for fakes."""

    http_get: HttpGet = http_get
    http_download: HttpDownload = http_download
    http_post_json: HttpPost = http_post_json
    http_status: HttpStatus = http_status
    # Host hook for latency records (Android: logcat + capped file); None = off.
    latency_sink: LatencySink | None = None
    load_ytdlp: Callable[[str | None], ModuleType] = load_ytdlp
    ytmusic_factory: Callable[[str | None, str], Any] = make_ytmusic
    spawn: Spawn = spawn_thread
    # Not `spawn`: the Android host's spawn reports every job as a finished download.
    lookup_spawn: Spawn = spawn_lookup
    # Host hook: files already on disk changed outside a spawned job (audit_downloads
    # swapped or retagged them), so Android re-syncs its MediaStore copies.
    files_changed: Callable[[], None] = lambda: None
    # Host hook: delete_local removed these private paths; Android deletes the
    # Music/tunedeck/ MediaStore row it exported for each and returns the bytes
    # that freed (0 where there is none). Hosts without a shared copy: 0.
    delete_exports: Callable[[list[str]], int] = lambda _paths: 0
    # Host hook: re-encode the audio at `src` into an Opus .m4a at `dst`
    # (src, dst, bitrate bps, sample rate Hz, channels) -> True on success, so
    # every download fits under shrink.LIMIT_BYTES. None: the host cannot (files stay as they are).
    shrink: Callable[[str, str, int, int, int], bool] | None = None
    # Host hook: True while shrink.py waits on the PC encoder (remote_shrink.py),
    # False after; Android holds its foreground service so it is not frozen meanwhile.
    shrink_hold: Callable[[bool], None] = lambda _on: None

    def replace(self, **changes: Any) -> Deps:
        """Copy with some dependencies swapped."""
        return dataclasses.replace(self, **changes)


@dataclass
class ShrinkState:
    """The background shrink pass (shrink.py): one at a time, re-scan when kicked mid-pass.

    `running` counts its live workers; `claimed` holds the paths they encode now.
    """

    lock: threading.Lock = field(default_factory=threading.Lock)
    running: int = 0
    again: bool = False
    claimed: set[str] = field(default_factory=set)


@dataclass(frozen=True)
class CoreConfig:
    """Parsed host config; see api.configure for the accepted keys."""

    state_dir: Path
    downloads_dir: Path
    youtube_available: bool
    ytdlp_path: str | None
    ytdlp: YtdlpConfig = field(default_factory=YtdlpConfig)
    cookies: str | None = None
    cookies_path: Path | None = None
    authuser: str = "0"
    # YouTube Data API v3 key: second original-title source (data_api.py); None = off.
    youtube_api_key: str | None = None
    # Optional backup directory that survives an uninstall (e.g. /sdcard/tunedeck/backup).
    backup_dir: Path | None = None

    @classmethod
    def from_mapping(cls, raw: p.Params) -> CoreConfig:
        """Validate a host-supplied dict (BadParams on anything malformed)."""
        state_dir = Path(p.req_str(raw, "state_dir"))
        downloads = p.opt_str(raw, "downloads_dir")
        cookies_path = p.opt_str(raw, "cookies_path")
        backup_dir = p.opt_str(raw, "backup_dir")
        return cls(
            state_dir=state_dir,
            downloads_dir=Path(downloads) if downloads else state_dir / "downloads",
            youtube_available=p.req_bool(raw, "youtube_available"),
            ytdlp_path=p.opt_str(raw, "ytdlp_path"),
            ytdlp=YtdlpConfig(
                js_runtime=p.opt_str(raw, "js_runtime"),
                js_runtime_path=p.opt_str(raw, "js_runtime_path"),
                remote_components=tuple(p.str_list(raw, "remote_components", required=False)),
                cookiefile=p.opt_str(raw, "cookiefile"),
                cachedir=p.opt_str(raw, "ytdlp_cachedir"),
                http_headers=p.str_map(raw, "http_headers"),
                logger=raw.get("ytdlp_logger"),
            ),
            cookies=p.opt_str(raw, "cookies"),
            cookies_path=Path(cookies_path) if cookies_path else None,
            authuser=p.opt_str(raw, "authuser", "0") or "0",
            youtube_api_key=p.opt_str(raw, "youtube_api_key") or None,
            backup_dir=Path(backup_dir) if backup_dir else None,
        )


class Core:
    """One configured core: caches the yt-dlp module and the YTMusic client."""

    def __init__(self, config: CoreConfig, deps: Deps) -> None:
        """Bind config + deps; nothing touches the network here."""
        if config.backup_dir is not None:
            restore(config.state_dir, config.backup_dir)

        _jf.set_mirror(config.state_dir, config.backup_dir)
        self.config = config
        self.deps = deps
        self.rss = RssStore(config.state_dir)
        self.downloads = DownloadManager(config.state_dir, config.downloads_dir, deps.spawn)
        self.sponsor = SponsorBlock(deps.http_get, config.downloads_dir)
        self.settings = SettingsStore(config.state_dir)
        self.innertube = Innertube(deps.http_post_json, probe=deps.http_status)
        # get_artist answers, shared by `artist` and the `artist_section` calls after it.
        self.artist_cache: TtlCache[dict[str, Any]] = TtlCache(ARTIST_CACHE_TTL_S)
        # oEmbed answers per video id (original_title.py).
        self.originals: TtlCache[Original] = TtlCache(ORIGINAL_CACHE_TTL_S, ORIGINAL_CACHE_ENTRIES)
        self.details: TtlCache[dict[str, Any]] = TtlCache(
            DETAILS_CACHE_TTL_S, DETAILS_CACHE_ENTRIES
        )
        self._lock = threading.RLock()
        self.shrinking = ShrinkState()
        # Shared by every yt-dlp use, exclusive while ytdlp_update swaps it.
        self.ytdlp_lock = SharedExclusiveLock()
        self._module: ModuleType | None = None
        self._client: Any = None
        self._cookie = config.cookies
        if self._cookie is None and config.cookies_path and config.cookies_path.is_file():
            self._cookie = config.cookies_path.read_text(encoding="utf-8").strip() or None

    def latency(self, **fields: Any) -> None:
        """Hand one latency record to the host sink (never raises)."""
        emit(self.deps.latency_sink, **fields)

    @property
    def cookie(self) -> str | None:
        """The captured YouTube cookie header, if logged in."""
        return self._cookie

    def require_youtube(self) -> None:
        """Raise unless the host said YouTube is reachable."""
        if not self.config.youtube_available:
            msg = "YouTube is not reachable on this host"
            raise YoutubeUnavailable(msg)

    def set_cookie(self, cookie: str | None) -> None:
        """Swap cookies (None = logout); persists 0600 when cookies_path is set."""
        with self._lock:
            self._cookie, self._client = cookie, None
            path = self.config.cookies_path
            if path is None:
                return
            if cookie is None:
                path.unlink(missing_ok=True)
                return
            path.parent.mkdir(parents=True, exist_ok=True)
            with contextlib.suppress(FileNotFoundError):
                path.unlink()
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(cookie)

    def module(self) -> ModuleType:
        """yt_dlp module, imported once (ExtractFailed if unavailable)."""
        with self._lock:
            if self._module is None:
                self._module = self.deps.load_ytdlp(self.config.ytdlp_path)
            return self._module

    def drop_module(self) -> None:
        """Forget the module so the next use re-imports (after an update)."""
        with self._lock:
            self._module = None

    def runtime(self) -> YtdlpRuntime:
        """yt-dlp wrapper bound to the current cookie."""
        return YtdlpRuntime(self.module(), self.config.ytdlp, self._cookie)

    def client(self) -> Any:
        """YTMusic client for the current cookie, built on first use."""
        with self._lock:
            if self._client is None:
                self._client = self.deps.ytmusic_factory(self._cookie, self.config.authuser)
            return self._client
