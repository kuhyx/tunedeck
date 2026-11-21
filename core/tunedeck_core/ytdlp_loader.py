"""Import yt-dlp at runtime: the master zipapp on Android, site-packages on desktop.

Split out of `ytdlp_runtime` (which runs extractions on the loaded module).
Re-importing after an update needs care: stale zipimport caches and yt-dlp's
import-time urllib3 patch both survive a plain re-import.
"""

from __future__ import annotations

import importlib
import re
import sys
import zipimport
from pathlib import Path
from types import ModuleType

from tunedeck_core.errors import ExtractFailed

_loaded_zipapp: str | None = None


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
