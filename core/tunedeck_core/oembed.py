"""The untranslated title and channel name of a video, from YouTube's oEmbed endpoint.

YouTube machine-translates video titles (and channel names) into the
viewer's language. InnerTube `/player` (we send hl=en), yt-dlp and
ytmusicapi all hand out that translation, and no request option is known to
switch it off, so the free fix does not exist. oEmbed answers the creator's
own `title` and `author_name` (what zpix1/yt-anti-translate relies on).
It answers 401 when the uploader disabled embedding; original_title.py then
tries its fallback sources.
"""

from __future__ import annotations

import json
from collections.abc import Callable, Mapping
from dataclasses import dataclass

from tunedeck_core.errors import CoreError

OEMBED_URL = "https://www.youtube.com/oembed"
WATCH_URL = "https://www.youtube.com/watch?v="

HttpGet = Callable[[str, Mapping[str, str] | None], bytes]


class OriginalMissing(Exception):
    """oEmbed gave no usable title (offline, embedding disabled, private, junk answer)."""


@dataclass(frozen=True)
class Original:
    """What the creator named the video and the channel."""

    title: str
    author: str | None


def fetch(http_get: HttpGet, video_id: str) -> Original:
    """Ask oEmbed for `video_id`; OriginalMissing on any failure."""
    try:
        raw = json.loads(http_get(OEMBED_URL, {"url": WATCH_URL + video_id, "format": "json"}))
        title, author = raw["title"], raw.get("author_name")
    except (CoreError, ValueError, TypeError, KeyError) as exc:
        msg = f"oembed {video_id}: {type(exc).__name__}: {exc}"
        raise OriginalMissing(msg) from exc
    if not isinstance(title, str) or not title.strip():
        msg = f"oembed {video_id}: no title"
        raise OriginalMissing(msg)
    return Original(title, author if isinstance(author, str) and author else None)
