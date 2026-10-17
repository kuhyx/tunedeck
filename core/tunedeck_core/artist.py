"""YouTube Music artist pages: `artist` (shelf previews) and `artist_section` (whole lists)."""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

from ytmusicapi.exceptions import YTMusicServerError

from tunedeck_core import params as p
from tunedeck_core import shapes
from tunedeck_core.core import Core
from tunedeck_core.errors import NotFound

JsonDict = dict[str, Any]
# Contract order; collabs is computed (no ytmusicapi shelf) and always listed.
SECTIONS = ("songs", "albums", "singles", "videos", "playlists", "related", "collabs")
TITLES = {
    "songs": "Songs",
    "albums": "Albums",
    "singles": "Singles",
    "videos": "Videos",
    "playlists": "Playlists",
    "related": "Fans might also like",
    "collabs": "Collaborations",
}
TRACK_SHELVES = ("songs", "videos")
COLLECTION_KIND = {
    "albums": "album",
    "singles": "album",
    "playlists": "playlist",
    "related": "artist",
}
ALBUM_SHELVES = ("albums", "singles")
COLLAB_SEARCH_LIMIT = 100
MIN_CREDITS = 2  # a collab credits the artist and at least one other
# YouTube answers 400 for a malformed browse id and 404 for an unknown one.
NOT_FOUND_STATUS = ("HTTP 400", "HTTP 404")


def _fetch(core: Core, artist_id: str) -> JsonDict:
    """get_artist through the core's short-lived cache; unknown ids -> NotFound."""

    def load() -> JsonDict:
        try:
            answer: JsonDict = core.client().get_artist(artist_id)
        except KeyError as exc:  # no musicImmersiveHeaderRenderer: not an artist page
            msg = f"no artist {artist_id}"
            raise NotFound(msg) from exc
        except YTMusicServerError as exc:
            if any(status in str(exc) for status in NOT_FOUND_STATUS):
                msg = f"no artist {artist_id}: {exc}"
                raise NotFound(msg) from exc
            raise
        return answer

    return core.artist_cache.get_or_load(artist_id, load)


def _shelf(artist: Mapping[str, Any], key: str) -> Mapping[str, Any]:
    shelf = artist.get(key)
    return shelf if isinstance(shelf, Mapping) else {}


def _has_more(key: str, shelf: Mapping[str, Any]) -> bool:
    if key in TRACK_SHELVES:
        return bool(shelf.get("browseId"))
    if key in ALBUM_SHELVES:
        return bool(shelf.get("browseId") and shelf.get("params"))
    return False


def _lists(key: str, results: list[Any]) -> JsonDict:
    if key in TRACK_SHELVES:
        return {"items": shapes.tracks(results), "collections": []}
    return {"items": [], "collections": shapes.collections(results, COLLECTION_KIND[key])}


def _section(key: str, lists: JsonDict, *, more: bool) -> JsonDict:
    return {"key": key, "title": TITLES[key], **lists, "more": more}


def artist(core: Core, params: p.Params) -> JsonDict:
    """ArtistPage: every shelf the page has (previews) plus the always-present collabs."""
    artist_id = p.req_str(params, "artist_id")
    page = _fetch(core, artist_id)
    sections = []
    for key in SECTIONS[:-1]:
        shelf = _shelf(page, key)
        results = shelf.get("results") or []
        if results:
            sections.append(_section(key, _lists(key, results), more=_has_more(key, shelf)))
    empty: JsonDict = {"items": [], "collections": []}
    sections.append(_section("collabs", empty, more=True))
    return {
        "id": artist_id,
        "name": page.get("name") or "",
        "thumbnail": shapes.last_thumbnail(page),
        "subscribers": page.get("subscribers"),
        "sections": sections,
    }


def _full_results(client: Any, key: str, shelf: Mapping[str, Any]) -> list[Any]:
    """Return the whole list behind a shelf, or the preview when there is no "more" link."""
    if not _has_more(key, shelf):
        return list(shelf.get("results") or [])
    if key in TRACK_SHELVES:
        return list(client.get_playlist(shelf["browseId"], limit=None).get("tracks") or [])
    return list(client.get_artist_albums(shelf["browseId"], shelf["params"], limit=None))


def _collabs(client: Any, page: Mapping[str, Any], artist_id: str) -> list[JsonDict]:
    """Tracks crediting artist_id plus someone else: the songs list, then a songs search."""
    me = artist_id.removeprefix("MPLA")
    songs = _full_results(client, "songs", _shelf(page, "songs"))
    name = page.get("name")
    found = client.search(name, filter="songs", limit=COLLAB_SEARCH_LIMIT) if name else []
    seen: set[str] = set()
    out = []
    for item in shapes.tracks([*songs, *found]):
        credited = me in item["artist_ids"] and len(item["artists"]) >= MIN_CREDITS
        if item["video_id"] in seen or not credited:
            continue
        seen.add(item["video_id"])
        out.append(item)
    return out


def artist_section(core: Core, params: p.Params) -> JsonDict:
    """Return the whole list behind one ArtistSection (see DOCS-api.md for each key's source)."""
    artist_id = p.req_str(params, "artist_id")
    key = p.choice(params, "section", SECTIONS)
    page = _fetch(core, artist_id)
    client = core.client()
    if key == "collabs":
        return {"items": _collabs(client, page, artist_id), "collections": []}
    return _lists(key, _full_results(client, key, _shelf(page, key)))
