"""`radio`: YouTube Music "Start radio" from a seed track (a watch playlist, radio=True).

ytmusicapi exposes no continuation token, so a caller extends the queue by
calling again with its LAST track's id and the returned `playlist_id`. Titles
are the list rows' own, like search/browse: the original (untranslated) title
and the no-AI-dub audio track are applied when a row is played or downloaded.
"""

from __future__ import annotations

from typing import Any

from tunedeck_core import params as p
from tunedeck_core import shapes
from tunedeck_core.core import Core

JsonDict = dict[str, Any]
RADIO_LIMIT = 25
# ytmusicapi's own default playlist for a video's radio.
RADIO_PREFIX = "RDAMVM"


def radio(core: Core, params: p.Params) -> JsonDict:
    """One radio page: tracks after the seed (seed and repeated ids dropped)."""
    video_id = p.req_str(params, "video_id")
    playlist_id = p.opt_str(params, "playlist_id")
    result = core.client().get_watch_playlist(
        videoId=video_id, playlistId=playlist_id, radio=True, limit=RADIO_LIMIT
    )
    seen = {video_id}
    tracks: list[JsonDict] = []
    for row in result.get("tracks") or []:
        row_id = row.get("videoId")
        if not row_id or row_id in seen:
            continue
        seen.add(row_id)
        tracks.append(shapes.watch_track(row))
    return {
        "playlist_id": result.get("playlistId") or playlist_id or RADIO_PREFIX + video_id,
        "tracks": tracks,
    }
