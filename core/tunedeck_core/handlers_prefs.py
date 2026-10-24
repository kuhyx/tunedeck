"""Contract methods for SponsorBlock, settings, saved UI state, the queue and resume points."""

from __future__ import annotations

import threading
from pathlib import Path
from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import BadParams, Internal
from tunedeck_core.jsonfile import read_json, write_json

JsonDict = dict[str, Any]


def sponsor_segments(core: Core, params: p.Params) -> JsonDict:
    """SponsorBlock segments for a video (cached; sidecar first when downloaded)."""
    return {"segments": core.sponsor.segments(p.req_str(params, "video_id"))}


def settings_get(core: Core, _params: p.Params) -> JsonDict:
    """Return the persisted Settings, defaults filled in."""
    return core.settings.get()


def settings_set(core: Core, params: p.Params) -> JsonDict:
    """Merge a partial Settings update; returns the full Settings."""
    return core.settings.update(params)


def queue_get(core: Core, _params: p.Params) -> JsonDict:
    """Return the player's saved queue snapshot (an opaque JSON object), or null."""
    try:
        snapshot = read_json(core.config.state_dir / "queue.json", None, dict)
    except Internal:
        snapshot = None  # a broken file just means "no saved queue"
    return {"snapshot": snapshot}


def queue_set(core: Core, params: p.Params) -> JsonDict:
    """Replace the saved queue snapshot (atomic write)."""
    write_json(core.config.state_dir / "queue.json", p.req_map(params, "snapshot"))
    return {}


def _view_path(core: Core) -> Path:
    return core.config.state_dir / "downloads_view.json"


def downloads_view_get(core: Core, _params: p.Params) -> JsonDict:
    """Return the Downloads screen's saved view (an opaque JSON object), or null."""
    try:
        view = read_json(_view_path(core), None, dict)
    except Internal:
        view = None  # a broken file just means "default view"
    return {"view": view}


def downloads_view_set(core: Core, params: p.Params) -> JsonDict:
    """Replace the saved Downloads view (atomic write)."""
    write_json(_view_path(core), p.req_map(params, "view"))
    return {}


# Resume points of long items (episodes, long videos), oldest first; the
# oldest are dropped past the cap so the file never grows without bound.
MAX_POSITIONS = 500
_positions_lock = threading.Lock()


def _positions_file(core: Core) -> Path:
    return core.config.state_dir / "positions.json"


def _read_positions(core: Core) -> dict[str, Any]:
    try:
        positions: dict[str, Any] = read_json(_positions_file(core), {}, dict)
    except Internal:
        return {}  # a broken file just means "no saved positions"
    return positions


def position_get(core: Core, params: p.Params) -> JsonDict:
    """Return the saved resume point of `key` in milliseconds, or null."""
    key = p.req_str(params, "key")
    with _positions_lock:
        value = _read_positions(core).get(key)
    return {"position_ms": value if isinstance(value, int) else None}


def position_set(core: Core, params: p.Params) -> JsonDict:
    """Save the resume point of `key`; null or 0 clears it (atomic write)."""
    key = p.req_str(params, "key")
    ms = params.get("position_ms")
    if ms is not None and (isinstance(ms, bool) or not isinstance(ms, int) or ms < 0):
        msg = "missing or invalid 'position_ms' (expected int >= 0 or null)"
        raise BadParams(msg)
    with _positions_lock:
        positions = _read_positions(core)
        positions.pop(key, None)  # re-inserted last: most recently saved
        if ms:
            positions[key] = ms
        while len(positions) > MAX_POSITIONS:
            positions.pop(next(iter(positions)))
        write_json(_positions_file(core), positions)
    return {}
