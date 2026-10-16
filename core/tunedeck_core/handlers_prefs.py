"""Contract methods for SponsorBlock segments and the app settings."""

from __future__ import annotations

from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core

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
