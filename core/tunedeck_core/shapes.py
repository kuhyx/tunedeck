"""Map ytmusicapi/yt-dlp JSON onto the DOCS-api.md Track / Playlist / Section shapes."""

from __future__ import annotations

import re
from collections.abc import Iterable, Mapping
from typing import Any

from tunedeck_core.timefmt import parse_duration, parse_spoken

JsonDict = dict[str, Any]
_DIGITS = re.compile(r"[\d,]+")
# ytmusicapi's `views`: "83", "81K", "4.1M", "1.2B" (English short scale).
_SHORT_COUNT = re.compile(r"^\s*([\d,]*\.?\d+)\s*([KMB]?)\s*$", re.IGNORECASE)
_SCALE = {"": 1, "K": 1_000, "M": 1_000_000, "B": 1_000_000_000}


def short_count(raw: object) -> int | None:
    """Return the int behind "81K" / "4.1M" / "12,345"; None when it is not a count."""
    match = _SHORT_COUNT.match(raw) if isinstance(raw, str) else None
    if match is None:
        return None
    number = float(match.group(1).replace(",", ""))
    return round(number * _SCALE[match.group(2).upper()])


def last_thumbnail(item: Mapping[str, Any]) -> str | None:
    """ytmusicapi/yt-dlp list thumbnails small to large; take the largest."""
    thumbs = item.get("thumbnails") or []
    for thumb in reversed(thumbs):
        if isinstance(thumb, Mapping) and isinstance(thumb.get("url"), str):
            return str(thumb["url"])
    return None


def _credits(item: Mapping[str, Any]) -> list[tuple[str, str | None]]:
    """(name, artist id) pairs, so Track.artists and artist_ids stay parallel."""
    pairs = [
        (str(a["name"]), a["id"] if isinstance(a.get("id"), str) else None)
        for a in item.get("artists") or []
        if isinstance(a, Mapping) and a.get("name")
    ]
    if not pairs and isinstance(item.get("artist"), str):
        pairs = [(item["artist"], None)]
    return pairs


def _artists(item: Mapping[str, Any]) -> list[str]:
    return [name for name, _id in _credits(item)]


def _album(item: Mapping[str, Any]) -> str | None:
    album = item.get("album")
    if isinstance(album, Mapping) and isinstance(album.get("name"), str):
        return str(album["name"])
    return None


def _liked(item: Mapping[str, Any]) -> bool | None:
    status = item.get("likeStatus")
    return None if status is None else status == "LIKE"


def _duration(item: Mapping[str, Any]) -> int | None:
    seconds = parse_duration(item.get("duration_seconds") or item.get("duration"))
    return parse_spoken(item.get("duration")) if seconds is None else seconds


def track(item: Mapping[str, Any]) -> JsonDict:
    """One Track (callers make sure `videoId` is present)."""
    pairs = _credits(item)
    channel = item.get("channelId")
    out: JsonDict = {
        "video_id": item.get("videoId"),
        "title": item.get("title") or "",
        "artists": [name for name, _id in pairs],
        "artist_ids": [artist_id for _name, artist_id in pairs],
        "album": _album(item),
        "duration_s": _duration(item),
        "thumbnail": last_thumbnail(item),
        "liked": _liked(item),
        "set_video_id": item.get("setVideoId"),
        "channel_id": channel if isinstance(channel, str) else None,
        "live": None,  # YouTube Music rows carry no live flag
        "view_count": short_count(item.get("views")),
        "published": None,  # nor an upload time
    }
    return out


def tracks(items: Iterable[Mapping[str, Any]]) -> list[JsonDict]:
    """Map a list, dropping entries without a videoId (Track.video_id is required)."""
    return [track(i) for i in items if i.get("videoId")]


def watch_track(item: Mapping[str, Any]) -> JsonDict:
    """One Track from a get_watch_playlist row (`thumbnail` list, `length` "3:07")."""
    return track(
        {**item, "thumbnails": item.get("thumbnail") or [], "duration": item.get("length")}
    )


def _subtitle(item: Mapping[str, Any]) -> str | None:
    names = _artists(item) if item.get("artists") else []
    author = item.get("author")
    if isinstance(author, list):
        names = names or [a["name"] for a in author if isinstance(a, Mapping) and a.get("name")]
    elif isinstance(author, str) and author:
        names = names or [author]
    return ", ".join(names) or None


def collection(item: Mapping[str, Any], kind: str) -> JsonDict:
    """One Collection (album/artist/playlist/podcast search hit, opened via browse)."""
    return {
        "browse_id": item.get("browseId") or item.get("playlistId"),
        "kind": kind,
        "title": item.get("title") or item.get("artist") or "",
        "subtitle": _subtitle(item),
        "thumbnail": last_thumbnail(item),
    }


def collections(items: Iterable[Mapping[str, Any]], kind: str) -> list[JsonDict]:
    """Map search hits of one kind; hits without any id are dropped."""
    found = (collection(i, kind) for i in items)
    return [c for c in found if c["browse_id"]]


def _count(value: object) -> int | None:
    if isinstance(value, int):
        return value
    match = _DIGITS.search(value) if isinstance(value, str) else None
    return int(match.group().replace(",", "")) if match else None


def playlist(item: Mapping[str, Any]) -> JsonDict:
    """One Playlist from a library entry or a get_playlist() answer."""
    return {
        "id": item.get("playlistId") or item.get("id"),
        "title": item.get("title") or "",
        "count": _count(item.get("count", item.get("trackCount"))),
        "thumbnail": last_thumbnail(item),
    }


def is_podcast(browse_id: str) -> bool:
    """Whether an id opens a podcast show (home rows list shows among playlists)."""
    return browse_id.removeprefix("VL").startswith("MPSP")


def _home_kind(item: Mapping[str, Any]) -> str:
    """Kind of a home row item that is no song: album, artist, podcast, else playlist / mix."""
    browse_id = str(item.get("browseId") or "")
    if is_podcast(browse_id or str(item.get("playlistId") or "")):
        return "podcast"
    if browse_id.startswith("MPRE"):
        return "album"
    if browse_id.startswith("UC") and not item.get("playlistId"):
        return "artist"
    return "playlist"


def section(row: Mapping[str, Any]) -> JsonDict:
    """One home Section: its songs, and its mixes / playlists / albums / artists."""
    contents = [c for c in row.get("contents") or [] if c]
    others = [c for c in contents if not c.get("videoId")]
    found = (collection(c, _home_kind(c)) for c in others)
    return {
        "title": row.get("title") or "",
        "items": tracks(contents),
        "collections": [c for c in found if c["browse_id"]],
    }
