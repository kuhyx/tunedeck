"""yt-dlp loaded at runtime: master zipapp on Android, installed package on desktop.

yt-dlp is in no manifest (SPEC); the host fetches it. Tests pass a fake module.
"""

from __future__ import annotations

import importlib
import re
import sys
import zipimport
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from pathlib import Path
from types import ModuleType
from typing import Any

from tunedeck_core.audiotrack import Choice
from tunedeck_core.cookies import inject_cookies
from tunedeck_core.errors import ExtractFailed, YtdlpNetworkError
from tunedeck_core.ytdlp_errors import classify, is_network
from tunedeck_core.ytdlp_select import TrackSelector

# Flat listings select no stream; streams and downloads use TrackSelector.
LISTING_FORMAT = "bestaudio/best"
WATCH_URL = "https://www.youtube.com/watch?v="
HLS_MIME = "application/x-mpegURL"  # live: yt-dlp falls back to muxed HLS
MIME_BY_EXT = {"m4a": "audio/mp4", "mp4": "audio/mp4", "webm": "audio/webm", "opus": "audio/ogg"}

_loaded_zipapp: str | None = None


@dataclass(frozen=True)
class YtdlpConfig:
    """Host-given knobs; js_runtime is "quickjs" (Android) or "deno" (desktop)."""

    js_runtime: str | None = None
    js_runtime_path: str | None = None
    remote_components: tuple[str, ...] = ()
    cookiefile: str | None = None
    # Where yt-dlp keeps solved player data (sig/n functions): without a
    # writable dir every extraction downloads and re-solves the player JS.
    cachedir: str | None = None
    http_headers: Mapping[str, str] = field(default_factory=dict)
    # yt-dlp logger object (debug/info/warning/error). Android keeps the
    # warnings so the host self-test can assert none said "no JS runtime".
    logger: Any = None


def _unwrap_percent_re() -> None:
    """Undo yt-dlp's import-time urllib3 `_PERCENT_RE` wrapper before a re-import.

    Each import wraps the current value; a wrapper around a wrapper loses
    `.sub` (its `__getattr__` calls `__getattribute__`), breaking every request.
    """
    url_module = sys.modules.get("urllib3.util.url")
    if url_module is None:
        return
    current = getattr(url_module, "_PERCENT_RE", None)
    while current is not None and not isinstance(current, re.Pattern):
        current = getattr(current, "re", None)
    if current is not None:
        url_module._PERCENT_RE = current  # type: ignore[attr-defined]  # noqa: SLF001


def _purge_modules() -> None:
    for name in [m for m in sys.modules if m == "yt_dlp" or m.startswith("yt_dlp.")]:
        del sys.modules[name]
    _unwrap_percent_re()


def load_ytdlp(zipapp_path: str | None) -> ModuleType:
    """Import yt_dlp from `zipapp_path` (replacing an older one) or site-packages."""
    global _loaded_zipapp  # noqa: PLW0603 - one process-wide import of yt_dlp
    if zipapp_path is not None:
        if not Path(zipapp_path).is_file():
            msg = f"yt-dlp is not installed at {zipapp_path}; run ytdlp_update"
            raise ExtractFailed(msg)
        if _loaded_zipapp is not None and _loaded_zipapp in sys.path:
            sys.path.remove(_loaded_zipapp)
        _purge_modules()
        # ytdlp_update overwrites the zipapp in place; zipimport would otherwise
        # reuse the old archive's directory (stale offsets -> garbage imports).
        sys.path_importer_cache.pop(zipapp_path, None)
        zipimport._zip_directory_cache.pop(zipapp_path, None)  # type: ignore[attr-defined]  # noqa: SLF001
        importlib.invalidate_caches()
        sys.path.insert(0, zipapp_path)
        _loaded_zipapp = zipapp_path
    try:
        module = importlib.import_module("yt_dlp")
        importlib.import_module("yt_dlp.version")
        importlib.import_module("yt_dlp.utils")
    except ImportError as exc:
        msg = f"cannot import yt_dlp: {exc}"
        raise ExtractFailed(msg) from exc
    return module


def module_version(module: ModuleType) -> str:
    """yt_dlp.version.__version__ (equals the master-builds release tag)."""
    return str(module.version.__version__)


def build_options(config: YtdlpConfig, fmt: str | TrackSelector) -> dict[str, Any]:
    """Build the YoutubeDL params shared by every call (`fmt` may be a selector)."""
    opts: dict[str, Any] = {
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "noplaylist": True,
        "format": fmt,
    }
    if config.js_runtime:
        runtime = {"path": config.js_runtime_path} if config.js_runtime_path else {}
        opts["js_runtimes"] = {config.js_runtime: runtime}
    if config.remote_components:
        opts["remote_components"] = list(config.remote_components)
    if config.cookiefile:
        opts["cookiefile"] = config.cookiefile
    if config.cachedir:
        opts["cachedir"] = config.cachedir
    if config.http_headers:
        opts["http_headers"] = dict(config.http_headers)
    if config.logger is not None:
        opts["logger"] = config.logger
        opts["no_warnings"] = False
    return opts


def _fraction(event: Mapping[str, Any]) -> float | None:
    if event.get("status") == "finished":
        return 1.0
    total = event.get("total_bytes") or event.get("total_bytes_estimate")
    if not total:
        return None
    return min(1.0, float(event.get("downloaded_bytes") or 0) / float(total))


# yt-dlp's `language_preference` for the "original" and the default audio track.
_ORIGINAL_TRACK, _DEFAULT_TRACK = 10, 5


def original_language(info: Mapping[str, Any]) -> str | None:
    """Return the video's own language from its audio formats (None when none says)."""
    audio = [
        f
        for f in info.get("formats") or []
        if f.get("acodec") != "none" and isinstance(f.get("language"), str) and f["language"]
    ]
    for wanted in (_ORIGINAL_TRACK, _DEFAULT_TRACK, None):
        for fmt in audio:
            if wanted is None or fmt.get("language_preference") == wanted:
                return str(fmt["language"])
    return None


class YtdlpRuntime:
    """Thin, typed wrapper around one loaded yt_dlp module."""

    def __init__(self, module: ModuleType, config: YtdlpConfig, cookie: str | None) -> None:
        """Bind the module, host config and (optional) captured cookie header."""
        self._module = module
        self._config = config
        self._cookie = cookie
        self._error: type[Exception] = module.utils.YoutubeDLError

    def version(self) -> str:
        """Version of the loaded yt-dlp."""
        return module_version(self._module)

    def _run(self, url: str, opts: dict[str, Any], *, download: bool) -> dict[str, Any]:
        try:
            with self._module.YoutubeDL(opts) as ydl:
                # yt-dlp saves its jar to `cookiefile` on close, so with a file
                # configured the file is the source and we never inject (no
                # plaintext copy of the in-memory cookie lands on disk).
                if self._cookie and not self._config.cookiefile:
                    inject_cookies(ydl.cookiejar, self._cookie)
                info: dict[str, Any] = ydl.extract_info(url, download=download)
        except self._error as exc:
            raise classify(exc) from exc
        except OSError as exc:  # a socket error yt-dlp let through unwrapped
            if not is_network(exc):
                raise
            raise YtdlpNetworkError(str(exc)) from exc
        return info

    def extract_audio(self, video_id: str) -> dict[str, Any]:
        """StreamInfo for the classifier's audio format; headers must be sent with the URL."""
        selector = TrackSelector(m4a_only=False)
        opts = build_options(self._config, selector)
        info = self._run(WATCH_URL + video_id, opts, download=False)
        if not info.get("url"):
            msg = f"no stream url for {video_id}"
            raise ExtractFailed(msg)
        duration = info.get("duration")
        return {
            "url": info["url"],
            "headers": dict(info.get("http_headers") or {}),
            "title": info.get("title") or "",
            "duration_s": int(duration) if duration is not None else None,
            "thumbnail": info.get("thumbnail"),
            "mime": HLS_MIME
            if str(info.get("protocol", "")).startswith("m3u8")
            else MIME_BY_EXT.get(str(info.get("ext"))),
            "live": bool(info.get("is_live")),
            "source": "ytdlp",
            **selector.stream_fields(),
        }

    def probe(self, video_id: str) -> Choice | None:
        """Return the track `download` would save, without downloading (audit_downloads)."""
        selector = TrackSelector(m4a_only=True)
        self._run(WATCH_URL + video_id, build_options(self._config, selector), download=False)
        return selector.choice

    def flat(self, url: str, items: str | None = None) -> dict[str, Any]:
        """Flat listing (search, channel tab, playlist); `items` is yt-dlp's "1-50" syntax."""
        opts = build_options(self._config, LISTING_FORMAT)
        opts["extract_flat"] = "in_playlist"
        # Rows then carry `timestamp`, parsed from YouTube's "3 years ago" text
        # (approximate: good for a relative age, never for a calendar date).
        # skip=authcheck: with cookies set, a tab whose webpage download
        # fails would raise "Playlists that require authentication ..."
        # instead of falling back to the API; nothing listed here is private.
        opts["extractor_args"] = {
            "youtubetab": {"approximate_date": [""], "skip": ["authcheck"]}
        }
        if items is not None:
            opts["playlist_items"] = items
        return self._run(url, opts, download=False)

    def details(self, video_id: str) -> dict[str, Any]:
        """Full (non-flat) metadata of one video: exact upload date, comment count, ..."""
        opts = build_options(self._config, LISTING_FORMAT)
        # Only metadata is wanted: a video with no playable format still answers.
        opts["ignore_no_formats_error"] = True
        return self._run(WATCH_URL + video_id, opts, download=False)

    def original(self, video_id: str) -> tuple[str, str | None] | None:
        """(title, uploader) as the creator wrote them; None when the language is unknown.

        yt-dlp always asks YouTube with hl=en (its default `lang`), so the
        plain `title` may be YouTube's English machine translation. The audio
        formats carry the video's own language (the "original" track, else
        the default one, else the language of the original-language captions);
        asked again with `lang=<that>`, yt-dlp takes the title YouTube shows a
        viewer of that language, which is the untranslated one. An English
        original needs no second call: hl=en already shows it untranslated.
        """
        opts = build_options(self._config, LISTING_FORMAT)
        opts["ignore_no_formats_error"] = True  # metadata only
        info = self._run(WATCH_URL + video_id, opts, download=False)
        lang = original_language(info)
        if lang is None:
            return None
        if lang.split("-")[0] != "en":
            in_lang = opts | {"extractor_args": {"youtube": {"lang": [lang]}}}
            info = self._run(WATCH_URL + video_id, in_lang, download=False)
        title = info.get("title")
        if not isinstance(title, str) or not title.strip():
            return None
        uploader = info.get("uploader") or info.get("channel")
        return title, str(uploader) if uploader else None

    def download(
        self, video_id: str, dest_dir: Path, progress: Callable[[float], None]
    ) -> tuple[Path, dict[str, Any], Choice | None]:
        """Download `video_id`'s chosen .m4a track into dest_dir; returns (path, info, choice)."""

        def hook(event: dict[str, Any]) -> None:
            fraction = _fraction(event)
            if fraction is not None:
                progress(fraction)

        selector = TrackSelector(m4a_only=True)
        opts = build_options(self._config, selector)
        opts["outtmpl"] = {"default": str(dest_dir / "%(id)s.%(ext)s")}
        opts["progress_hooks"] = [hook]
        info = self._run(WATCH_URL + video_id, opts, download=True)
        downloads = info.get("requested_downloads") or []
        if not downloads or not downloads[0].get("filepath"):
            msg = f"yt-dlp reported no file for {video_id}"
            raise ExtractFailed(msg)
        path = Path(downloads[0]["filepath"])
        if path.suffix != ".m4a":
            msg = f"expected .m4a, got {path.name}"
            raise ExtractFailed(msg)
        return path, info, selector.choice
