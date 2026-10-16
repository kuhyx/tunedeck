"""App preferences (auto-download, SponsorBlock) as settings.json in the state dir.

Kept by the core rather than the Flutter side so both hosts share one store
and the web build keeps them even when the wrapper changes port (an origin
change would empty localStorage). Everything defaults to ON.
"""

from __future__ import annotations

import threading
from pathlib import Path
from typing import Any

from tunedeck_core import params as p
from tunedeck_core.errors import BadParams, Internal
from tunedeck_core.jsonfile import read_json, write_json
from tunedeck_core.sponsorblock import CATEGORIES

JsonDict = dict[str, Any]
_FLAGS = ("auto_download", "sponsorblock")
_KEYS = {*_FLAGS, "sponsor_categories"}


def _flag(raw: object) -> bool:
    return raw if isinstance(raw, bool) else True


def _categories(raw: object) -> dict[str, bool]:
    stored = raw if isinstance(raw, dict) else {}
    return {c: _flag(stored.get(c)) for c in CATEGORIES}


class SettingsStore:
    """Reads fill in defaults; writes merge a validated partial update."""

    def __init__(self, state_dir: Path) -> None:
        """Use `<state_dir>/settings.json` (created on the first write)."""
        self._path = state_dir / "settings.json"
        self._lock = threading.Lock()

    def _raw(self) -> JsonDict:
        try:
            data: JsonDict = read_json(self._path, {}, dict)
        except Internal:
            return {}  # a hand-broken file must not lock the user out of settings
        return data

    def get(self) -> JsonDict:
        """Return the full Settings shape; absent/invalid values get defaults."""
        raw = self._raw()
        flags = {k: _flag(raw.get(k)) for k in _FLAGS}
        return {**flags, "sponsor_categories": _categories(raw.get("sponsor_categories"))}

    def update(self, patch: p.Params) -> JsonDict:
        """Apply a partial update (BadParams, and no write, on anything invalid)."""
        unknown = set(patch) - _KEYS
        if unknown:
            msg = f"unknown settings {sorted(unknown)}"
            raise BadParams(msg)
        cats = p.opt_map(patch, "sponsor_categories")
        if any(c not in CATEGORIES or not isinstance(v, bool) for c, v in cats.items()):
            msg = "sponsor_categories must map known categories to bool"
            raise BadParams(msg)
        flags = {k: p.req_bool(patch, k) for k in _FLAGS if k in patch}
        with self._lock:
            current = self.get()
            current.update(flags)
            current["sponsor_categories"] |= cats
            write_json(self._path, current)
        return current
