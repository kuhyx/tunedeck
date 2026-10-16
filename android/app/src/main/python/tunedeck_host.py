"""Minimal Android host for the tunedeck core API (phase-1 spike).

Implements only ``ytdlp_version``, ``ytdlp_update`` and ``extract_audio`` from
DOCS-api.md; the real logic moves to ``core/tunedeck_core`` later. Kotlin calls
:func:`init` once, then :func:`call` with a method name and JSON params, and
gets a JSON object back (an ``{"error": {code, message}}`` envelope on failure).

yt-dlp is never bundled: :func:`ytdlp_update` downloads the newest zipapp from
``yt-dlp/yt-dlp-master-builds``, verifies it against SHA2-256SUMS, stores it
under a versioned name and imports it from ``sys.path``.
"""

from __future__ import annotations

import hashlib
import json
import os
import ssl
import subprocess
import sys
import threading
import urllib.error
import urllib.request
import zipimport
from pathlib import Path
from typing import Any

import certifi

_LATEST = "https://api.github.com/repos/yt-dlp/yt-dlp-master-builds/releases/latest"
_ZIPAPP_ASSET = "yt-dlp"
_SUMS_ASSET = "SHA2-256SUMS"
_LOCK = threading.RLock()  # extract -> _ensure_loaded -> update re-enters
_SSL = ssl.create_default_context(cafile=certifi.where())
_STATE: dict[str, Any] = {"files": None, "qjs": None, "loaded": None, "warnings": []}


class ApiError(Exception):
    """An error the API reports as ``{"error": {code, message}}``."""

    def __init__(self, code: str, message: str) -> None:
        """Store the DOCS-api error ``code`` and a human ``message``."""
        super().__init__(message)
        self.code = code


def init(files_dir: str, native_lib_dir: str) -> None:
    """Record app paths; the QuickJS binary ships as ``libqjs.so``."""
    _STATE["files"] = Path(files_dir)
    _STATE["qjs"] = str(Path(native_lib_dir) / "libqjs.so")


def call(method: str, params_json: str) -> str:
    """Dispatch one API call and return its JSON-encoded result."""
    try:
        params = json.loads(params_json or "{}")
        handler = _METHODS.get(method)
        if handler is None or not isinstance(params, dict):
            raise ApiError("bad_params", f"unknown method or params: {method}")
        return json.dumps(handler(params))
    except ApiError as e:
        return json.dumps({"error": {"code": e.code, "message": str(e)}})
    except ValueError as e:
        return json.dumps({"error": {"code": "bad_params", "message": str(e)}})
    except Exception as e:  # noqa: BLE001 -- the channel must always answer
        return json.dumps({"error": {"code": "internal", "message": repr(e)}})


def last_warnings() -> str:
    """Return (and clear) yt-dlp warnings logged since the last call, as JSON."""
    warnings, _STATE["warnings"] = _STATE["warnings"], []
    return json.dumps(warnings)


def js_runtime_status() -> str:
    """Diagnose the bundled QuickJS: path, exec bit and its ``--help`` banner."""
    path = _STATE["qjs"]
    status: dict[str, Any] = {"path": path, "executable": os.access(path, os.X_OK)}
    try:
        done = subprocess.run(  # noqa: S603 -- our own bundled binary
            [path, "--help"], capture_output=True, text=True, timeout=10, check=False
        )
        status["returncode"] = done.returncode
        status["banner"] = (done.stdout or done.stderr).splitlines()[:1]
    except OSError as e:
        status["error"] = repr(e)
    return json.dumps(status)


def _store() -> Path:
    store = _STATE["files"] / "ytdlp"
    store.mkdir(parents=True, exist_ok=True)
    return store


def _fetch(url: str, *, accept: str = "*/*") -> bytes:
    request = urllib.request.Request(url, headers={"Accept": accept})
    try:
        with urllib.request.urlopen(request, timeout=30, context=_SSL) as response:
            return response.read()
    except (urllib.error.URLError, TimeoutError) as e:
        raise ApiError("network", f"{url}: {e}") from e


def _installed_tag() -> str | None:
    marker = _store() / "current.json"
    if not marker.exists():
        return None
    tag = json.loads(marker.read_text())["tag"]
    return tag if (_store() / f"yt-dlp-{tag}.zip").exists() else None


def _activate(tag: str) -> None:
    """Make ``yt-dlp-<tag>.zip`` the imported yt_dlp, dropping any older one."""
    if _STATE["loaded"] == tag:
        return
    path = str(_store() / f"yt-dlp-{tag}.zip")
    for name in [m for m in sys.modules if m.split(".")[0] in {"yt_dlp", "yt_dlp_ejs"}]:
        del sys.modules[name]
    sys.path[:] = [p for p in sys.path if "/ytdlp/yt-dlp-" not in p]
    sys.path_importer_cache.clear()
    zipimport._zip_directory_cache.clear()
    sys.path.insert(0, path)
    import yt_dlp

    if yt_dlp.version.__version__ != tag:
        msg = f"zipapp {tag} reports {yt_dlp.version.__version__}"
        raise ApiError("internal", msg)
    _STATE["loaded"] = tag


def _ensure_loaded() -> str:
    tag = _STATE["loaded"] or _installed_tag()
    if tag is None:
        return ytdlp_update({})["version"]
    _activate(tag)
    return tag


def ytdlp_version(_params: dict[str, Any]) -> dict[str, Any]:
    """``{version?}``: the yt-dlp build in use, or null before any download."""
    with _LOCK:
        tag = _STATE["loaded"] or _installed_tag()
        if tag is not None:
            _activate(tag)
        return {"version": tag}


def ytdlp_update(_params: dict[str, Any]) -> dict[str, Any]:
    """``{version, updated}``: install the latest master build if it is new."""
    with _LOCK:
        release = json.loads(_fetch(_LATEST, accept="application/vnd.github+json"))
        tag = release["tag_name"]
        if _installed_tag() == tag:
            _activate(tag)
            return {"version": tag, "updated": False}
        assets = {a["name"]: a["browser_download_url"] for a in release["assets"]}
        sums = _fetch(assets[_SUMS_ASSET]).decode()
        want = next(
            line.split()[0]
            for line in sums.splitlines()
            if line.split()[-1] == _ZIPAPP_ASSET
        )
        blob = _fetch(assets[_ZIPAPP_ASSET])
        if hashlib.sha256(blob).hexdigest() != want:
            raise ApiError("network", f"yt-dlp {tag}: SHA2-256 mismatch")
        target = _store() / f"yt-dlp-{tag}.zip"
        _atomic_write(target, blob)
        _activate(tag)
        _atomic_write(_store() / "current.json", json.dumps({"tag": tag}).encode())
        for old in _store().glob("yt-dlp-*.zip"):
            if old != target:
                old.unlink()
        return {"version": tag, "updated": True}


def _atomic_write(target: Path, data: bytes) -> None:
    part = target.with_name(target.name + ".part")
    part.write_bytes(data)
    os.replace(part, target)


class _Logger:
    """yt-dlp logger: keep warnings and errors for :func:`last_warnings`."""

    def debug(self, msg: str) -> None:
        """Drop debug and info output."""

    def info(self, msg: str) -> None:
        """Drop info output."""

    def warning(self, msg: str) -> None:
        """Keep a warning."""
        _STATE["warnings"].append(msg)

    def error(self, msg: str) -> None:
        """Keep an error alongside the warnings."""
        _STATE["warnings"].append(msg)


def extract_audio(params: dict[str, Any]) -> dict[str, Any]:
    """``StreamInfo`` for the best audio-only stream of ``video_id``."""
    video_id = params.get("video_id")
    if not isinstance(video_id, str) or not video_id:
        raise ApiError("bad_params", "video_id is required")
    with _LOCK:
        _ensure_loaded()
    import yt_dlp

    options = {
        "quiet": True,
        "noprogress": True,
        "logger": _Logger(),
        "format": "bestaudio[ext=m4a]/bestaudio/best",
        "skip_download": True,
        "noplaylist": True,
        "cachedir": str(_STATE["files"] / "ytdlp-cache"),
        "js_runtimes": {"quickjs": {"path": _STATE["qjs"]}},
    }
    url = f"https://www.youtube.com/watch?v={video_id}"
    try:
        with yt_dlp.YoutubeDL(options) as ydl:
            info = ydl.extract_info(url, download=False)
    except yt_dlp.utils.DownloadError as e:
        raise ApiError("extract_failed", str(e)) from e
    duration = info.get("duration")
    return {
        "url": info["url"],
        "headers": dict(info.get("http_headers") or {}),
        "title": info.get("title") or video_id,
        "duration_s": int(duration) if duration else None,
        "thumbnail": info.get("thumbnail"),
        "mime": f"audio/{'mp4' if info.get('ext') == 'm4a' else info.get('ext')}",
    }


_METHODS = {
    "ytdlp_version": ytdlp_version,
    "ytdlp_update": ytdlp_update,
    "extract_audio": extract_audio,
}
