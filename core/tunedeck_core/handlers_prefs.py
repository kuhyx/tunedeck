"""Contract methods for SponsorBlock segments, the app settings and the saved queue."""

from __future__ import annotations

from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import Internal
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
