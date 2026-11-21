"""Rule 8: a played title is the untranslated oEmbed original, never a play failure."""

from __future__ import annotations

import json
import threading
from collections.abc import Callable, Mapping
from typing import Any

import pytest

from tests.conftest import World
from tests.test_innertube import _answer
from tunedeck_core import api, oembed, original_title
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


def _player(nohl: Mapping[str, Any] | Exception) -> Callable[..., Mapping[str, Any]]:
    """The extraction's /player (hl=en) answers "Song"; a no-hl request gets `nohl`."""

    def answer(body: Mapping[str, Any], _headers: Mapping[str, str]) -> Mapping[str, Any]:
        if "hl" in body["context"]["client"]:
            return _answer()
        if isinstance(nohl, Exception):
            raise nohl
        return nohl

    return answer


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
