"""Rule 8: a played title is the untranslated oEmbed original, never a play failure."""

from __future__ import annotations

import json
import threading
from collections.abc import Callable, Mapping
from typing import Any

import pytest

from tests.conftest import FakeYtdlpError, World
from tests.test_innertube import _answer
from tunedeck_core import api, oembed, original_title
from tunedeck_core import data_api as data_api_mod
from tunedeck_core.core import spawn_lookup
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL

ORIGINAL = {"title": "Ein Lied", "author_name": "Kanal", "type": "video"}


def _route(world: World, body: bytes | Exception) -> None:
    world.http.routes[oembed.OEMBED_URL] = body


def _oembed_requests(world: World) -> list[dict[str, str] | None]:
    return [params for url, params in world.http.requests if url == oembed.OEMBED_URL]


def _title_events(world: World) -> list[dict[str, Any]]:
    return [r for r in world.latency if r["event"] == "title_original"]


def _play(world: World, **params: Any) -> dict[str, Any]:
    return api.call("extract_audio", {"video_id": "abc", **params})


def test_fetch_asks_oembed_for_the_watch_url() -> None:
    seen: list[tuple[str, Mapping[str, str] | None]] = []

    def get(url: str, params: Mapping[str, str] | None) -> bytes:
        seen.append((url, params))
        return json.dumps(ORIGINAL).encode()

    assert oembed.fetch(get, "abc") == oembed.Original("Ein Lied", "Kanal")
    assert seen == [
        (oembed.OEMBED_URL, {"url": "https://www.youtube.com/watch?v=abc", "format": "json"})
    ]


@pytest.mark.parametrize(
    ("body", "author"),
    [
        ({"title": "T"}, None),
        ({"title": "T", "author_name": ""}, None),
        ({"title": "T", "author_name": 3}, None),
    ],
)
def test_fetch_author_is_optional(body: dict[str, Any], author: str | None) -> None:
    def get(_url: str, _params: Mapping[str, str] | None) -> bytes:
        return json.dumps(body).encode()

    assert oembed.fetch(get, "abc") == oembed.Original("T", author)


@pytest.mark.parametrize(
    "body",
    [
        NetworkError("HTTP 401"),  # embedding disabled
        b"<html>",
        b"[]",
        b'"x"',
        b'{"author_name": "x"}',
        b'{"title": ""}',
        b'{"title": 3}',
    ],
)
def test_play_keeps_the_extractor_title_when_oembed_fails(
    world: World, body: bytes | Exception
) -> None:
    world.http.post_routes[PLAYER_URL] = _player(NetworkError("HTTP 500"))
    _route(world, body)
    world.configure()
    info = _play(world)
    assert (info["url"], info["title"]) == ("https://g/a", "Song")
    (event,) = _title_events(world)
    assert {k: event[k] for k in ("side", "video_id", "ok")} == {
        "side": "core",
        "video_id": "abc",
        "ok": False,
    }


def test_innertube_title_is_replaced_by_the_original(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer()  # videoDetails.title "Song" (hl=en)
    _route(world, json.dumps(ORIGINAL).encode())
    world.configure()
    assert _play(world)["title"] == "Ein Lied"
    assert _title_events(world) == []


def test_ytdlp_title_is_replaced_by_the_original(world: World) -> None:
    world.ydl.extractor = lambda _y, _u, _d: {"url": "https://g/y", "ext": "m4a", "title": "Y"}
    _route(world, json.dumps(ORIGINAL).encode())
    world.configure()
    info = _play(world, mode="ytdlp")
    assert (info["source"], info["title"]) == ("ytdlp", "Ein Lied")


def test_original_is_cached_but_a_failure_is_not(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _player(NetworkError("offline"))
    _route(world, NetworkError("offline"))
    world.configure()
    assert _play(world)["title"] == "Song"
    _route(world, json.dumps(ORIGINAL).encode())
    assert _play(world)["title"] == "Ein Lied"
    assert _play(world)["title"] == "Ein Lied"
    assert len(_oembed_requests(world)) == 2


def test_bad_params_send_no_oembed_request(world: World) -> None:
    world.configure()
    assert _play(world, mode="x")["error"]["code"] == "bad_params"
    assert _oembed_requests(world) == []


def test_slow_oembed_never_delays_a_play_past_the_wait(
    world: World, monkeypatch: pytest.MonkeyPatch
) -> None:
    gate = threading.Event()
    threads: list[threading.Thread] = []
    original_get = world.http.get

    def slow_get(url: str, params: Mapping[str, str] | None = None) -> bytes:
        if url == oembed.OEMBED_URL:
            gate.wait(5)
        return original_get(url, params)

    def spawn(fn: Callable[[], None]) -> None:
        threads.append(threading.Thread(target=fn, daemon=True))
        threads[-1].start()

    monkeypatch.setattr(original_title, "PLAY_WAIT_S", 0.01)
    world.http.post_routes[PLAYER_URL] = _answer()
    _route(world, json.dumps(ORIGINAL).encode())
    deps = world.deps().replace(http_get=slow_get, lookup_spawn=spawn)
    monkeypatch.setattr(world, "deps", lambda: deps)
    world.configure()
    assert _play(world)["title"] == "Song"
    (event,) = _title_events(world)
    assert (event["ok"], event["error"]) == (False, "timeout")
    gate.set()
    threads[0].join(5)
    monkeypatch.setattr(original_title, "PLAY_WAIT_S", 5)  # a cache hit, not a race
    assert _play(world)["title"] == "Ein Lied"  # the late answer was cached


def test_default_lookup_spawn_runs_off_the_calling_thread() -> None:
    ran = threading.Event()
    names: list[str] = []

    def job() -> None:
        names.append(threading.current_thread().name)
        ran.set()

    spawn_lookup(job)
    assert ran.wait(5)
    assert names == ["tunedeck-lookup"]


def test_play_lookup_never_uses_the_download_spawn(
    world: World, monkeypatch: pytest.MonkeyPatch
) -> None:
    # The Android host's `spawn` reports every job it runs as a finished download.
    jobs: list[Callable[[], None]] = []
    deps = world.deps().replace(spawn=jobs.append)
    monkeypatch.setattr(world, "deps", lambda: deps)
    world.http.post_routes[PLAYER_URL] = _answer()
    _route(world, json.dumps(ORIGINAL).encode())
    world.configure()
    assert _play(world)["title"] == "Ein Lied"
    assert jobs == []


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


def _player(nohl: Mapping[str, Any] | Exception) -> Callable[..., Mapping[str, Any]]:
    """The extraction's /player (hl=en) answers "Song"; a no-hl request gets `nohl`."""

    def answer(body: Mapping[str, Any], _headers: Mapping[str, str]) -> Mapping[str, Any]:
        if "hl" in body["context"]["client"]:
            return _answer()
        if isinstance(nohl, Exception):
            raise nohl
        return nohl

    return answer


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


# --- yt-dlp asked in the video's own language: after /player without hl ---


def _ytdlp_original(lang: str | None, *, preference: int = 10) -> Callable[..., dict[str, Any]]:
    """Fake yt-dlp: hl=en answers the translation; `lang=<original>` answers the original."""

    def extract(ydl: Any, _url: str, _download: bool) -> dict[str, Any]:
        asked = ((ydl.params.get("extractor_args") or {}).get("youtube") or {}).get("lang")
        if asked == [lang]:
            return {"title": "Ein Lied", "uploader": "Kanal"}
        audio = {"acodec": "mp4a.40.2", "language": lang, "language_preference": preference}
        return {"title": "A Song", "uploader": "Channel", "formats": [{"acodec": "none"}, audio]}

    return extract


def _ytdlp_fails(_y: Any, _u: str, _d: bool) -> dict[str, Any]:
    raise FakeYtdlpError("HTTP Error 403")


def _lang_args(world: World) -> list[Any]:
    return [i.params.get("extractor_args", {}).get("youtube") for i in world.ydl.instances]


@pytest.mark.title_fallback
def test_embedding_disabled_player_miss_gets_the_original_from_ytdlp_lang(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original("de")
    world.configure()
    assert _play(world)["title"] == "Ein Lied"
    (event,) = _title_events(world)
    assert (event["ok"], event["source"], event["title"]) == (True, "ytdlp_lang", "Ein Lied")
    assert "player_nohl" in event["oembed_error"]
    assert _lang_args(world) == [None, {"lang": ["de"]}]


@pytest.mark.title_fallback
def test_embedding_disabled_ytdlp_lang_is_cached_for_download_and_retag(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original("de", preference=5)  # default track, no "original"
    world.configure()
    assert api._core is not None
    for _ in range(2):
        assert original_title.lookup(api._core, "abc") == oembed.Original("Ein Lied", "Kanal")
    assert len(world.ydl.instances) == 2


@pytest.mark.title_fallback
@pytest.mark.parametrize("lang", ["en", "en-US"])
def test_embedding_disabled_english_original_needs_one_ytdlp_call(world: World, lang: str) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original(lang)
    world.configure()
    assert api._core is not None
    assert original_title.lookup(api._core, "abc") == oembed.Original("A Song", "Channel")
    assert _lang_args(world) == [None]


@pytest.mark.title_fallback
@pytest.mark.parametrize("extractor", [_ytdlp_original(None), _ytdlp_fails])
def test_embedding_disabled_ytdlp_lang_failing_keeps_the_extractor_title(
    world: World, extractor: Callable[..., dict[str, Any]]
) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = extractor
    world.configure()
    assert _play(world)["title"] == "Song"
    (event,) = _title_events(world)
    assert event["ok"] is False
    for source in ("oembed", "player_nohl", "ytdlp_lang"):
        assert source in event["error"]


@pytest.mark.title_fallback
def test_embedding_disabled_caption_language_and_empty_answer(world: World) -> None:
    """A language known only from captions still counts; an empty title is a failure."""

    def extract(ydl: Any, _u: str, _d: bool) -> dict[str, Any]:
        if ydl.params.get("extractor_args"):
            return {"title": " ", "uploader": "Kanal"}
        return {"title": "A Song", "formats": [{"acodec": "opus", "language": "pl"}]}

    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = extract
    world.configure()
    assert api._core is not None
    assert original_title.lookup(api._core, "abc") is None
    assert _lang_args(world) == [None, {"lang": ["pl"]}]


@pytest.mark.title_fallback
def test_embedding_disabled_player_hit_never_asks_ytdlp(world: World) -> None:
    _embedding_disabled(world, NOHL)
    world.ydl.extractor = _ytdlp_original("de")
    world.configure()
    assert _play(world)["title"] == "Eigener Titel"
    assert world.ydl.instances == []
