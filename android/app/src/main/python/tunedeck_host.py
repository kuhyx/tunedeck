"""Android host for the shared tunedeck core (``core/tunedeck_core``).

Kotlin calls :func:`init` once, then :func:`call` with a method name and JSON
params for every DOCS-api.md method; both go straight to
``tunedeck_core.api``. Nothing here re-implements core logic: the yt-dlp
master update (checksummed against SHA2-256SUMS), extraction, ytmusicapi,
RSS and downloads all live in the core, which desktop shares.

What stays host-side is only what is Android-specific: app paths, the
bundled QuickJS binary, a yt-dlp logger whose warnings the debug self-test
reads (:func:`last_warnings`), a download-finished hook so Kotlin can
copy the file into the shared ``Music/tunedeck/`` collection, a
delete hook so ``delete_local`` removes that copy too, and a shrink hook
(Android's own Opus encoder) that keeps every download under 10 MB, and
the YouTube DNS fallback (``gfe_dns``) that only this process gets.
"""

from __future__ import annotations

import json
import os
import subprocess
import threading
import time
from collections.abc import Callable
from pathlib import Path
from typing import Any

from tunedeck_core import api, gfe_dns
from tunedeck_core.core import Deps

_STATE: dict[str, Any] = {"qjs": None, "warnings": [], "listener": None}
_WARN_LOCK = threading.Lock()
ZIPAPP_NAME = "yt-dlp.zip"


class _Logger:
    """yt-dlp logger: keep warnings and errors for :func:`last_warnings`."""

    def debug(self, msg: str) -> None:
        """Drop debug and info output."""

    def info(self, msg: str) -> None:
        """Drop info output."""

    def warning(self, msg: str) -> None:
        """Keep a warning."""
        with _WARN_LOCK:
            _STATE["warnings"].append(msg)

    def error(self, msg: str) -> None:
        """Keep an error alongside the warnings."""
        self.warning(msg)


def _adopt_spike_zipapp(store: Path) -> None:
    """Reuse a zipapp the phase-1 spike stored as ``yt-dlp-<tag>.zip``."""
    target = store / ZIPAPP_NAME
    old = sorted(store.glob("yt-dlp-*.zip"))
    if old and not target.exists():
        old[-1].replace(target)
    for leftover in [*store.glob("yt-dlp-*.zip"), store / "current.json"]:
        leftover.unlink(missing_ok=True)


def _notify_download_finished() -> None:
    listener = _STATE["listener"]
    if listener is None:
        return
    try:
        listener.downloadFinished()
    except Exception:  # noqa: BLE001, S110 -- an export failure must not fail the job
        pass


def _delete_exports(paths: list[str]) -> int:
    """Core ``delete_exports`` hook: the bytes Kotlin freed, any failure 0.

    Kotlin deletes the MediaStore rows it exported for ``paths``.
    """
    listener = _STATE["listener"]
    if listener is None:
        return 0
    try:
        freed = int(listener.deleteExports(json.dumps(paths)))
    except Exception:  # noqa: BLE001 -- the private files are already gone
        return 0
    return max(freed, 0)


def _shrink(src: str, dst: str, bitrate: int, sample_rate: int, channels: int) -> bool:
    """Core ``shrink`` hook: Kotlin's platform-codec Opus encoder (AudioShrink.kt)."""
    listener = _STATE["listener"]
    if listener is None:
        return False
    try:
        return bool(listener.shrink(src, dst, bitrate, sample_rate, channels))
    except Exception:  # noqa: BLE001 -- recorded as the file's shrink_error
        return False


def _shrink_hold(on: bool) -> None:  # noqa: FBT001 -- the core hook's one flag
    """Core ``shrink_hold`` hook: keep ShrinkService up while the PC encodes a file."""
    listener = _STATE["listener"]
    if listener is None:
        return
    try:
        listener.shrinkHold(on)
    except Exception:  # noqa: BLE001,S110 -- best effort: only the freeze guard is lost
        pass


def _latency(record: dict[str, Any]) -> None:
    """Core latency sink: stamp the record and hand it to Kotlin (logcat + file)."""
    listener = _STATE["listener"]
    if listener is not None:
        listener.latency(json.dumps({"t": int(time.time() * 1000), **record}))


def _spawn(fn: Callable[[], None]) -> None:
    """Core download executor: one thread per job, then tell Kotlin."""

    def run() -> None:
        try:
            fn()
        finally:
            _notify_download_finished()

    threading.Thread(target=run, name="tunedeck-download", daemon=True).start()


def init(
    files_dir: str,
    native_lib_dir: str,
    cookies: str | None = None,
    listener: Any = None,
    backup_dir: str | None = None,
) -> None:
    """Configure the core with app-private paths.

    ``cookies`` is the decrypted Cookie header Kotlin keeps in its Keystore
    vault (never written in plaintext); ``listener`` is a Kotlin object with
    ``downloadFinished()``, ``deleteExports(pathsJson): Long`` and
    ``shrink(src, dst, bitrate, sampleRate, channels): Boolean`` and
    ``shrinkHold(on)``. ``backup_dir`` (None without the
    all-files permission) is where the core mirrors its state so it survives
    an uninstall; the core restores from it on a fresh install.
    """
    # The home DNS sinkholes YouTube for the rest of the phone; this process
    # alone reaches it through Google's front ends (tunedeck_core/gfe_dns.py).
    gfe_dns.install()
    files = Path(files_dir)
    store = files / "ytdlp"
    store.mkdir(parents=True, exist_ok=True)
    _adopt_spike_zipapp(store)
    _STATE["qjs"] = str(Path(native_lib_dir) / "libqjs.so")
    _STATE["listener"] = listener
    api.configure(
        {
            "state_dir": str(files / "state"),
            # App-private; Kotlin copies finished files to Music/tunedeck/.
            "downloads_dir": str(files / "downloads"),
            "backup_dir": backup_dir,
            "ytdlp_path": str(store / ZIPAPP_NAME),
            "ytdlp_cachedir": str(store / "cache"),
            "js_runtime": "quickjs",
            "js_runtime_path": _STATE["qjs"],
            "youtube_available": True,
            "cookies": cookies or None,
            "ytdlp_logger": _Logger(),
        },
        Deps(
            spawn=_spawn,
            latency_sink=_latency,
            files_changed=_notify_download_finished,
            delete_exports=_delete_exports,
            shrink=_shrink if listener is not None else None,
            shrink_hold=_shrink_hold,
        ),
    )


def call(method: str, params_json: str) -> str:
    """Dispatch one DOCS-api.md call; always returns a JSON object string."""
    return api.call_json(method, params_json)


def last_warnings() -> str:
    """Return (and clear) yt-dlp warnings logged since the last call, as JSON."""
    with _WARN_LOCK:
        warnings, _STATE["warnings"] = _STATE["warnings"], []
    return json.dumps(warnings)


def js_runtime_status() -> str:
    """Diagnose the bundled QuickJS: path, exec bit and its ``--help`` banner."""
    path = _STATE["qjs"]
    status: dict[str, Any] = {"path": path, "executable": os.access(path, os.X_OK)}
    try:
        done = subprocess.run(
            [path, "--help"], capture_output=True, text=True, timeout=10, check=False
        )
        status["returncode"] = done.returncode
        status["banner"] = (done.stdout or done.stderr).splitlines()[:1]
    except OSError as e:
        status["error"] = repr(e)
    return json.dumps(status)
