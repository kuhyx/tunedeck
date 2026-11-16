"""DEBUG BUILDS ONLY: fault switches for the adb device checks.

`SelfTestReceiver` routes `fault_title_lookup {"on": bool, "tag": str}` here.
On, every original-title lookup (oEmbed, the no-hl /player, yt-dlp in the
video's language, the Data API) fails as one dead lookup would, so
`check_android_e2e.sh title_fail` can show a play still starting with the
extractor title and logging `title_original ok:false`. A real outage cannot do
that: the lookups share YouTube's hosts with extraction. The switch replaces
`original_title._cached`, the one entry both plays and `retag` go through, so
an earlier success in the cache cannot hide it. `tag` lands in the error text
so a check can find its own latency record. Release APKs do not ship this file.
"""

# ruff: noqa: INP001 - a top-level Chaquopy module, like tunedeck_host.py
from __future__ import annotations

import json

from tunedeck_core import original_title
from tunedeck_core.core import Core
from tunedeck_core.oembed import Original, OriginalMissing

_REAL = original_title._cached  # noqa: SLF001 - the seam this switch replaces


def title_lookup_fault(on: bool, tag: str) -> str:  # noqa: FBT001 - called from Kotlin
    """Turn the title-lookup fault on or off; returns the new state as JSON."""

    def failing(_core: Core, video_id: str) -> Original:
        msg = f"selftest fault {tag}: every title lookup off for {video_id}"
        raise OriginalMissing(msg)

    original_title._cached = failing if on else _REAL  # noqa: SLF001
    return json.dumps({"fault_title_lookup": on, "tag": tag})
