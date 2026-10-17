"""yt-dlp loaded at runtime: master zipapp on Android, installed package on desktop.

yt-dlp is in no manifest (SPEC); the host fetches it. Tests pass a fake module.
"""

from __future__ import annotations

import importlib
import sys
import zipimport
from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from pathlib import Path
from types import ModuleType
from typing import Any

from tunedeck_core.cookies import inject_cookies
from tunedeck_core.errors import ExtractFailed
from tunedeck_core.shapes import last_thumbnail

STREAM_FORMAT = "bestaudio[ext=m4a]/bestaudio"
# Downloads must be AAC-in-MP4: WebM/Opus cannot be tagged without ffmpeg (SPEC).
DOWNLOAD_FORMAT = "bestaudio[ext=m4a]"
WATCH_URL = "https://www.youtube.com/watch?v="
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


def _purge_modules() -> None:
    for name in [m for m in sys.modules if m == "yt_dlp" or m.startswith("yt_dlp.")]:
        del sys.modules[name]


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


def build_options(config: YtdlpConfig, fmt: str) -> dict[str, Any]:
    """Build the YoutubeDL params shared by every call."""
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
            raise ExtractFailed(str(exc)) from exc
        return info

    def extract_audio(self, video_id: str) -> dict[str, Any]:
        """StreamInfo for the best audio format; headers must be sent with the URL."""
        opts = build_options(self._config, STREAM_FORMAT)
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
            "mime": MIME_BY_EXT.get(str(info.get("ext"))),
            "live": bool(info.get("is_live")),
            "source": "ytdlp",
        }

    def search_youtube(self, query: str, limit: int) -> list[dict[str, Any]]:
        """All of YouTube (not just Music), flat results mapped to Track."""
        opts = build_options(self._config, STREAM_FORMAT)
        opts["extract_flat"] = "in_playlist"
        info = self._run(f"ytsearch{limit}:{query}", opts, download=False)
        return [_flat_track(e) for e in info.get("entries") or [] if e.get("id")]

    def download(
        self, video_id: str, dest_dir: Path, progress: Callable[[float], None]
    ) -> tuple[Path, dict[str, Any]]:
        """Download `video_id` as .m4a into dest_dir; returns (path, info)."""

        def hook(event: dict[str, Any]) -> None:
            fraction = _fraction(event)
            if fraction is not None:
                progress(fraction)

        opts = build_options(self._config, DOWNLOAD_FORMAT)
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
        return path, info


def _flat_track(entry: Mapping[str, Any]) -> dict[str, Any]:
    channel = entry.get("channel") or entry.get("uploader")
    duration = entry.get("duration")
    return {
        "video_id": entry["id"],
        "title": entry.get("title") or "",
        "artists": [channel] if channel else [],
        "album": None,
        "duration_s": int(duration) if duration is not None else None,
        "thumbnail": last_thumbnail(entry),
        "liked": None,
        "set_video_id": None,
    }
