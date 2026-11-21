"""Original title when embedding is disabled: /player without hl, then the Data API."""

from __future__ import annotations

import json
from collections.abc import Mapping
from typing import Any

import pytest

from tests.conftest import World
from tests.test_innertube import _answer
from tests.test_original_title import (
    ORIGINAL,
    _oembed_requests,
    _play,
    _player,
    _route,
    _title_events,
)
from tunedeck_core import api
from tunedeck_core import data_api as data_api_mod
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL

# Embedding disabled: oEmbed answers 401. yt-dlp always sends hl=en (its
# _extract_context overwrites hl), so the second source is our own /player
# call with no hl at all; the Data API v3 (needs a key) is the third.
KEY = "test-key"
SNIPPET = {"items": [{"snippet": {"title": "Daten-Titel", "channelTitle": "Kanal"}}]}
NOHL = _answer(
    videoDetails={"title": "Eigener Titel", "author": "Kanal"},
    microformat={"playerMicroformatRenderer": {"title": {"simpleText": "Mikro-Titel"}}},
)
BOT = {
    "playabilityStatus": {
        "status": "LOGIN_REQUIRED",
        "reason": "Sign in to confirm you're not a bot",
    }
}


def _nohl_posts(world: World) -> list[dict[str, Any]]:
    return [
        b for u, b, _h in world.http.posts if u == PLAYER_URL and "hl" not in b["context"]["client"]
    ]


def _embedding_disabled(
    world: World, nohl: Mapping[str, Any] | Exception, data_api: bytes | Exception = b"{}"
) -> None:
    world.http.post_routes[PLAYER_URL] = _player(nohl)
    _route(world, NetworkError("HTTP 401"))
    world.http.routes[data_api_mod.VIDEOS_URL] = data_api


def _data_api_requests(world: World) -> list[dict[str, str] | None]:
    return [params for url, params in world.http.requests if url == data_api_mod.VIDEOS_URL]


def test_embedding_disabled_play_gets_the_no_hl_player_title(world: World) -> None:
    _embedding_disabled(world, NOHL)
    world.configure()  # no Data API key needed
    assert _play(world)["title"] == "Eigener Titel"
    (event,) = _title_events(world)
    assert (event["ok"], event["source"]) == (True, "player_nohl")
    # Both candidates go into the event until the phone probe picks one.
    assert (event["details_title"], event["microformat_title"]) == ("Eigener Titel", "Mikro-Titel")
    assert "oembed" in event["oembed_error"]
    (body,) = _nohl_posts(world)
    assert body["videoId"] == "abc"
    assert _data_api_requests(world) == []


def test_embedding_disabled_microformat_title_when_details_has_none(world: World) -> None:
    _embedding_disabled(world, NOHL | {"videoDetails": {}})
    world.configure()
    assert _play(world)["title"] == "Mikro-Titel"


def test_embedding_disabled_player_failing_falls_back_to_the_data_api(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"), json.dumps(SNIPPET).encode())
    world.configure(youtube_api_key=KEY)
    assert _play(world)["title"] == "Daten-Titel"
    (event,) = _title_events(world)
    assert (event["ok"], event["source"]) == (True, "data_api")
    (params,) = _data_api_requests(world)
    assert params == {"part": "snippet", "id": "abc", "key": KEY}  # no hl: no localization


@pytest.mark.parametrize(
    "nohl",
    [NetworkError("HTTP 500"), NetworkError("429", 429), BOT, _answer(videoDetails={})],
)
@pytest.mark.parametrize(
    "data_api",
    [NetworkError(f"403 for url ...&key={KEY}"), b'{"items": []}', b"<html>", b'{"items": [{}]}'],
)
def test_embedding_disabled_all_failing_keeps_the_extractor_title(
    world: World, nohl: Mapping[str, Any] | Exception, data_api: bytes | Exception
) -> None:
    _embedding_disabled(world, nohl, data_api)
    world.configure(youtube_api_key=KEY)
    assert _play(world)["title"] == "Song"
    (event,) = _title_events(world)
    assert event["ok"] is False
    for source in ("oembed", "player_nohl", "data_api"):
        assert source in event["error"]
    assert KEY not in json.dumps(world.latency)
    # A refused title request never pauses playback's fast path.
    assert _play(world)["source"] == "innertube"


def test_embedding_disabled_without_a_key_sends_no_data_api_request(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"), json.dumps(SNIPPET).encode())
    world.configure()
    assert _play(world)["title"] == "Song"
    assert _data_api_requests(world) == []


def test_embeddable_video_makes_no_fallback_request(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _player(NOHL)
    _route(world, json.dumps(ORIGINAL).encode())
    world.configure(youtube_api_key=KEY)
    assert _play(world)["title"] == "Ein Lied"
    assert (_nohl_posts(world), _data_api_requests(world), _title_events(world)) == ([], [], [])


def _no_title_lookup(world: World) -> None:
    assert (_oembed_requests(world), _nohl_posts(world), _data_api_requests(world)) == ([], [], [])


def test_list_rows_make_no_title_lookup(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _player(NOHL)
    world.ytm.answers["search"] = [{"videoId": "v1", "title": "S", "artists": [{"name": "A"}]}]
    world.configure(youtube_api_key=KEY)
    assert api.call("search_music", {"query": "q", "filter": "songs"})["items"]
    _no_title_lookup(world)


def test_channel_rows_make_no_title_lookup(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _player(NOHL)
    entries = [
        {"id": f"v{i}", "title": f"T{i}", "url": f"https://www.youtube.com/watch?v=v{i}"}
        for i in range(25)
    ]
    world.ydl.extractor = lambda _y, _u, _d: {
        "channel": "Chan",
        "title": "Chan",
        "entries": entries,
    }
    world.configure(youtube_api_key=KEY)
    assert len(api.call("channel", {"channel_id": "UCchan", "tab": "videos"})["items"]) == 25
    _no_title_lookup(world)
