"""Second untranslated-title source: YouTube Data API v3 `snippet.title` (oEmbed 401s)."""

from __future__ import annotations

import json

from tunedeck_core.errors import CoreError
from tunedeck_core.oembed import HttpGet, Original, OriginalMissing

VIDEOS_URL = "https://www.googleapis.com/youtube/v3/videos"


def fetch(http_get: HttpGet, key: str, video_id: str) -> Original:
    """Return the creator's snippet title (no `hl`: not localized); OriginalMissing on failure."""
    try:
        raw = json.loads(http_get(VIDEOS_URL, {"part": "snippet", "id": video_id, "key": key}))
        snippet = raw["items"][0]["snippet"]
        title, author = snippet["title"], snippet.get("channelTitle")
    except (CoreError, ValueError, TypeError, KeyError, IndexError, AttributeError) as exc:
        detail = str(exc).replace(key, "<key>")  # requests errors quote the URL
        msg = f"data_api {video_id}: {type(exc).__name__}: {detail}"
        raise OriginalMissing(msg) from exc
    if not isinstance(title, str) or not title.strip():
        msg = f"data_api {video_id}: no title"
        raise OriginalMissing(msg)
    return Original(title, author if isinstance(author, str) and author else None)
