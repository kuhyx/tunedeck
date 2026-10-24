"""Map yt-dlp flat entries (extract_flat="in_playlist") onto Track / Collection.

Entry keys follow yt-dlp's extractor/youtube/_tab.py: `_extract_video` (videos),
`_extract_channel_renderer` (channels), `_extract_lockup_view_model` and the
`playlistRenderer` branch of `_grid_entries` (playlists).
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from typing import Any

from tunedeck_core.shapes import last_thumbnail

JsonDict = dict[str, Any]
CHANNEL_PATH = "/channel/"
PLAYLIST_PATH = "/playlist?list="


def _live(entry: Mapping[str, Any]) -> bool | None:
    status = entry.get("live_status")
    return None if status is None else status == "is_live"


def opt_int(value: object) -> int | None:
    """Return a JSON number as int (bools and anything else give None)."""
    if isinstance(value, bool) or not isinstance(value, int | float):
        return None
    return int(value)


def flat_track(entry: Mapping[str, Any]) -> JsonDict:
    """One Track from a flat video entry (callers make sure `id` is present)."""
    channel = entry.get("channel") or entry.get("uploader")
    return {
        "video_id": entry["id"],
        "title": entry.get("title") or "",
        "artists": [channel] if channel else [],
        # The uploader is a YouTube channel, not a YouTube Music artist: it is
        # opened with `channel` (channel_id), never with `artist`.
        "artist_ids": [None] if channel else [],
        "album": None,
        "duration_s": opt_int(entry.get("duration")),
        "thumbnail": last_thumbnail(entry),
        "liked": None,
        "set_video_id": None,
        "channel_id": entry.get("channel_id"),
        "live": _live(entry),
        # A live row's count is `concurrent_view_count` (watching now): not views.
        "view_count": opt_int(entry.get("view_count")),
        # Approximate epoch seconds ("3 years ago"); see YtdlpRuntime.flat.
        "published": opt_int(entry.get("timestamp")),
    }


def _is_video(entry: Mapping[str, Any]) -> bool:
    url = str(entry.get("url") or "")
    return bool(entry.get("id")) and CHANNEL_PATH not in url and PLAYLIST_PATH not in url


def flat_tracks(entries: Iterable[Mapping[str, Any]]) -> list[JsonDict]:
    """Every video entry as a Track (channels, playlists and id-less rows dropped)."""
    return [flat_track(e) for e in entries if _is_video(e)]


def _https(url: str | None) -> str | None:
    # Channel avatars come protocol-relative ("//yt3.ggpht.com/...").
    return "https:" + url if url and url.startswith("//") else url


def _channel(entry: Mapping[str, Any]) -> JsonDict:
    return {
        "browse_id": entry.get("channel_id") or entry.get("id"),
        "kind": "channel",
        "title": entry.get("channel") or entry.get("title") or "",
        "subtitle": entry.get("uploader_id"),
        "thumbnail": _https(last_thumbnail(entry)),
    }


def _playlist(entry: Mapping[str, Any]) -> JsonDict:
    return {
        "browse_id": entry.get("id"),
        "kind": "yt_playlist",
        "title": entry.get("title") or "",
        "subtitle": entry.get("channel") or entry.get("uploader"),
        "thumbnail": _https(last_thumbnail(entry)),
    }


def flat_collections(entries: Iterable[Mapping[str, Any]], kind: str) -> list[JsonDict]:
    """Channel or yt_playlist Collections, picked by URL shape (not by trusting `sp`)."""
    path, build = (CHANNEL_PATH, _channel) if kind == "channel" else (PLAYLIST_PATH, _playlist)
    found = (build(e) for e in entries if path in str(e.get("url") or ""))
    return [c for c in found if c["browse_id"]]
