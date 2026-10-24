"""`video_details`: what a flat search row lacks (exact upload date, comment count).

One full yt-dlp extraction per video (seconds, and it shares the IP with
playback), so answers are cached per id and the app asks a few at a time.
"""

from __future__ import annotations

import re
from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.ytflat import opt_int

JsonDict = dict[str, Any]
_YYYYMMDD = re.compile(r"^(\d{4})(\d{2})(\d{2})$")


def _iso_date(raw: object) -> str | None:
    match = _YYYYMMDD.match(raw) if isinstance(raw, str) else None
    return "-".join(match.groups()) if match else None


def details_shape(video_id: str, info: dict[str, Any]) -> JsonDict:
    """VideoDetails from a full yt-dlp info dict; anything missing stays null."""
    return {
        "video_id": video_id,
        "upload_date": _iso_date(info.get("upload_date")),
        "timestamp": opt_int(info.get("timestamp")),
        "view_count": opt_int(info.get("view_count")),
        "like_count": opt_int(info.get("like_count")),
        "comment_count": opt_int(info.get("comment_count")),
    }


def video_details(core: Core, params: p.Params) -> JsonDict:
    """Full metadata of one video (cached; failures are not cached)."""
    video_id = p.req_str(params, "video_id")

    def load() -> JsonDict:
        with core.ytdlp_lock.shared():
            return details_shape(video_id, core.runtime().details(video_id))

    return dict(core.details.get_or_load(video_id, load))
