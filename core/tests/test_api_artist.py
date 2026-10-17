"""artist / artist_section: YouTube Music artist pages (fixtures follow ytmusicapi 1.12.3)."""

from __future__ import annotations

from typing import Any

import pytest
from ytmusicapi.exceptions import YTMusicServerError

from tests.conftest import World
from tunedeck_core import api
from tunedeck_core.ttlcache import TtlCache

OASIS = {"name": "Oasis", "id": "UCoasis"}
LIAM = {"name": "Liam Gallagher", "id": "UCliam"}
SOLO = {"videoId": "s1", "title": "Wonderwall", "artists": [OASIS], "album": {"name": "Morning"}}
DUET = {"videoId": "s2", "title": "Duet", "artists": [OASIS, LIAM]}
# get_artist: parse_playlist_items songs + parse_channel_contents shelves.
ARTIST: dict[str, Any] = {
    "name": "Oasis",
    "channelId": "UCsubscribeOnly",  # NOT the page id (ytmusicapi warns)
    "subscribers": "3.86M",
    "thumbnails": [{"url": "small"}, {"url": "big"}],
    "songs": {"browseId": "VLPLsongs", "results": [SOLO]},
    "albums": {
        "browseId": "UCalbums",
        "params": "p-albums",
        "results": [{"title": "Morning", "browseId": "MPRE1", "year": "1995"}],
    },
    "singles": {
        "browseId": "UCalbums",
        "params": None,
        "results": [{"title": "One", "browseId": "MPRE2"}],
    },
    "videos": {
        "browseId": "VLPLvideos",
        "results": [{"title": "Live", "videoId": "v1", "artists": [OASIS], "views": "3M"}],
    },
    "playlists": {"browseId": None, "results": [{"title": "Best of", "playlistId": "PLbest"}]},
    "related": {"browseId": None, "results": [{"browseId": "UCverve", "title": "The Verve"}]},
}


def _section(page: dict[str, Any], key: str) -> dict[str, Any]:
    return next(s for s in page["sections"] if s["key"] == key)


def test_artist_page_previews(world: World) -> None:
    world.ytm.answers["get_artist"] = ARTIST
    world.configure()
    page = api.call("artist", {"artist_id": "UCoasis"})
    assert (page["id"], page["name"], page["thumbnail"], page["subscribers"]) == (
        "UCoasis",
        "Oasis",
        "big",
        "3.86M",
    )
    keys = ["songs", "albums", "singles", "videos", "playlists", "related", "collabs"]
    assert [s["key"] for s in page["sections"]] == keys
    songs = _section(page, "songs")
    assert (songs["title"], songs["more"], songs["collections"]) == ("Songs", True, [])
    assert songs["items"][0]["artist_ids"] == ["UCoasis"]
    albums = _section(page, "albums")
    assert (albums["items"], albums["more"]) == ([], True)
    assert albums["collections"][0] == {
        "browse_id": "MPRE1",
        "kind": "album",
        "title": "Morning",
        "subtitle": None,
        "thumbnail": None,
    }
    assert _section(page, "singles")["more"] is False  # no params -> preview is all we get
    assert _section(page, "videos")["items"][0]["video_id"] == "v1"
    playlists = _section(page, "playlists")
    assert (playlists["more"], playlists["collections"][0]["kind"]) == (False, "playlist")
    related = _section(page, "related")["collections"][0]
    assert (related["browse_id"], related["kind"]) == ("UCverve", "artist")
    assert _section(page, "collabs") == {
        "key": "collabs",
        "title": "Collaborations",
        "items": [],
        "collections": [],
        "more": True,
    }


def test_artist_page_without_shelves(world: World) -> None:
    world.ytm.answers["get_artist"] = {"name": "New", "songs": {"browseId": None}}
    world.configure()
    page = api.call("artist", {"artist_id": "MPLAUCnew"})
    assert page == {
        "id": "MPLAUCnew",
        "name": "New",
        "thumbnail": None,
        "subscribers": None,
        "sections": [
            {
                "key": "collabs",
                "title": "Collaborations",
                "items": [],
                "collections": [],
                "more": True,
            }
        ],
    }


def test_artist_sections_full_lists_and_cache(world: World) -> None:
    a = world.ytm.answers
    a["get_artist"] = ARTIST
    a["get_playlist"] = lambda browse_id, **_: {
        "tracks": [SOLO, DUET]
        if browse_id == "VLPLsongs"
        else [{"videoId": "v1"}, {"videoId": "v2"}]
    }
    a["get_artist_albums"] = [{"browseId": "MPRE1", "title": "Morning"}, {"browseId": "MPRE3"}]
    a["search"] = [
        DUET,
        {"videoId": "s3", "title": "Feat", "artists": [{"name": "X", "id": "UCx"}, OASIS]},
        {"videoId": "s4", "title": "Cover", "artists": [{"name": "X", "id": "UCx"}, LIAM]},
        {"videoId": "s5", "title": "Alone", "artists": [OASIS]},
    ]
    world.configure()

    def section(key: str) -> dict[str, Any]:
        return api.call("artist_section", {"artist_id": "UCoasis", "section": key})

    assert [t["video_id"] for t in section("songs")["items"]] == ["s1", "s2"]
    assert ("get_playlist", ("VLPLsongs",), {"limit": None}) in world.ytm.calls
    albums = section("albums")
    assert (albums["items"], [c["browse_id"] for c in albums["collections"]]) == (
        [],
        ["MPRE1", "MPRE3"],
    )
    assert world.ytm.calls[-1] == ("get_artist_albums", ("UCalbums", "p-albums"), {"limit": None})
    assert [c["browse_id"] for c in section("singles")["collections"]] == ["MPRE2"]
    assert [t["video_id"] for t in section("videos")["items"]] == ["v1", "v2"]
    assert ("get_playlist", ("VLPLvideos",), {"limit": None}) in world.ytm.calls
    assert section("playlists")["collections"][0]["browse_id"] == "PLbest"
    assert section("related")["collections"][0]["kind"] == "artist"
    collabs = section("collabs")
    assert [t["video_id"] for t in collabs["items"]] == ["s2", "s3"]
    assert ("search", ("Oasis",), {"filter": "songs", "limit": 100}) in world.ytm.calls
    assert sum(1 for c in world.ytm.calls if c[0] == "get_artist") == 1


def test_artist_section_missing_shelf_and_bad_params(world: World) -> None:
    world.ytm.answers["get_artist"] = {
        "name": "Quiet",
        "songs": {"browseId": None, "results": [SOLO]},
    }
    world.configure()
    songs = api.call("artist_section", {"artist_id": "UCq", "section": "songs"})
    assert [t["video_id"] for t in songs["items"]] == ["s1"]
    assert api.call("artist_section", {"artist_id": "UCq", "section": "albums"}) == {
        "items": [],
        "collections": [],
    }
    bad = api.call("artist_section", {"artist_id": "UCq", "section": "shows"})
    assert bad["error"]["code"] == "bad_params"
    assert api.call("artist", {})["error"]["code"] == "bad_params"


@pytest.mark.parametrize(
    ("failure", "code"),
    [
        (KeyError("header"), "not_found"),
        (YTMusicServerError("Server returned HTTP 404: Not Found.\nRequested entity"), "not_found"),
        (
            YTMusicServerError("Server returned HTTP 400: Bad Request.\ninvalid argument"),
            "not_found",
        ),
        (YTMusicServerError("Server returned HTTP 503: Unavailable.\n"), "network"),
    ],
)
def test_unknown_artist_is_not_found(world: World, failure: Exception, code: str) -> None:
    world.ytm.answers["get_artist"] = failure
    world.configure()
    assert api.call("artist", {"artist_id": "UCnope"})["error"]["code"] == code
    section = api.call("artist_section", {"artist_id": "UCnope", "section": "collabs"})
    assert section["error"]["code"] == code


def test_ttl_cache_expires_and_stays_bounded() -> None:
    now = [0.0]
    cache: TtlCache[int] = TtlCache(ttl_s=10, max_entries=2, clock=lambda: now[0])
    calls: list[str] = []

    def load(key: str) -> int:
        calls.append(key)
        return len(calls)

    assert cache.get_or_load("a", lambda: load("a")) == 1
    assert cache.get_or_load("a", lambda: load("a")) == 1
    now[0] = 11
    assert cache.get_or_load("a", lambda: load("a")) == 2
    cache.get_or_load("b", lambda: load("b"))
    cache.get_or_load("c", lambda: load("c"))  # evicts the oldest ("a")
    assert cache.get_or_load("a", lambda: load("a")) == 5
    assert calls == ["a", "a", "b", "c", "a"]
