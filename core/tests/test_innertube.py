"""InnerTube fast path: parsing, fallbacks, rate-limit cooldown, extract modes."""

from __future__ import annotations

import sys
import types
from typing import Any

import pytest

from tests.conftest import World
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL, FastPathMiss, Innertube, RateLimited, Titles
from tunedeck_core.innertube_clients import YTDLP_CLIENTS_MODULE, client_for


def _answer(**over: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        "responseContext": {"visitorData": "VIS"},
        "playabilityStatus": {"status": "OK"},
        "videoDetails": {
            "title": "Song",
            "lengthSeconds": "212",
            "thumbnail": {"thumbnails": [{"url": "t1"}, {"url": "t2"}]},
        },
        "streamingData": {
            "adaptiveFormats": [
                {"mimeType": 'video/mp4; codecs="avc1"', "url": "https://g/v", "bitrate": 9},
                {"mimeType": 'audio/webm; codecs="opus"', "url": "https://g/o", "bitrate": 160},
                {"mimeType": 'audio/mp4; codecs="mp4a.40.2"', "url": "https://g/a", "bitrate": 130},
                {"mimeType": 'audio/mp4; codecs="mp4a"', "signatureCipher": "s=x&url=y"},
                {
                    "mimeType": 'audio/mp4; codecs="mp4a"',
                    "url": "https://g/t?n=abc",
                    "bitrate": 999,
                },
            ]
        },
    }
    base.update(over)
    return base


class Clock:
    now = 0.0

    def __call__(self) -> float:
        return self.now


def _tube(world: World, answer: Any) -> tuple[Innertube, Clock]:
    world.http.post_routes[PLAYER_URL] = answer
    clock = Clock()
    return Innertube(world.http.post, clock=clock), clock


def test_picks_m4a_without_cipher_or_n(world: World) -> None:
    tube, _ = _tube(world, _answer())
    info = tube.extract("abc")
    assert info == {
        "url": "https://g/a",
        "headers": {"User-Agent": info["headers"]["User-Agent"]},
        "title": "Song",
        "duration_s": 212,
        "thumbnail": "t2",
        "mime": "audio/mp4",
        "live": False,
        "source": "innertube",
        "ai_dub": False,
        "audio_track": info["audio_track"],
    }
    assert info["audio_track"]["chosen"]["acont"] is None  # single-track video
    assert "Safari" in info["headers"]["User-Agent"]
    url, body, headers = world.http.posts[0]
    assert (url, body["videoId"], body["context"]["client"]["clientName"]) == (
        PLAYER_URL,
        "abc",
        "VISIONOS",
    )
    assert headers["X-YouTube-Client-Name"] == "101"
    assert "X-Goog-Visitor-Id" not in headers


def test_visitor_id_is_reused(world: World) -> None:
    tube, _ = _tube(world, _answer())
    tube.extract("a")
    tube.extract("b")
    _, body, headers = world.http.posts[1]
    assert headers["X-Goog-Visitor-Id"] == "VIS"
    assert body["context"]["client"]["visitorData"] == "VIS"


def test_master_client_definition_wins_once_loaded(
    world: World, monkeypatch: pytest.MonkeyPatch
) -> None:
    master = types.ModuleType("master")
    master.INNERTUBE_CLIENTS = {  # type: ignore[attr-defined]
        "visionos": {
            "INNERTUBE_CONTEXT": {"client": {"clientName": "VISIONOS", "clientVersion": "9.99"}},
            "INNERTUBE_CONTEXT_CLIENT_NAME": 101,
        },
    }
    monkeypatch.setitem(sys.modules, YTDLP_CLIENTS_MODULE, master)
    tube, _ = _tube(world, _answer(responseContext={"visitorData": 5}))
    tube.extract("a")
    assert world.http.posts[0][1]["context"]["client"]["clientVersion"] == "9.99"
    master.INNERTUBE_CLIENTS["visionos"] = {}
    assert client_for("visionos").context["clientVersion"] == "1.02"


def test_identity_less_first_request_is_retried_as_the_visitor_it_learned(world: World) -> None:
    def answer(body: dict[str, Any], headers: dict[str, str]) -> dict[str, Any]:
        if "X-Goog-Visitor-Id" in headers:
            return _answer()
        check = {"status": "LOGIN_REQUIRED", "reason": "Sign in to confirm you're not a bot"}
        return _answer(playabilityStatus=check)

    tube, _ = _tube(world, answer)
    assert tube.extract("a")["url"] == "https://g/a"
    assert [("X-Goog-Visitor-Id" in h) for _, _, h in world.http.posts] == [False, True]
    assert not tube.cooling_down()
    tube.extract("b")
    assert len(world.http.posts) == 3  # the visitor is kept: no more retries


def test_second_client_is_tried_after_a_miss(world: World) -> None:
    def answer(body: dict[str, Any], headers: dict[str, str]) -> dict[str, Any]:
        if body["context"]["client"]["clientName"] == "VISIONOS":
            return _answer(playabilityStatus={"status": "ERROR", "reason": "unavailable"})
        return _answer()

    tube, _ = _tube(world, answer)
    info = tube.extract("a")
    assert "Oculus" not in info["headers"]["User-Agent"]  # UA is the client's own
    assert "vr.oculus" in info["headers"]["User-Agent"]
    assert [b["context"]["client"]["clientName"] for _, b, _ in world.http.posts] == [
        "VISIONOS",
        "ANDROID_VR",
    ]


def test_opus_when_no_m4a(world: World) -> None:
    streaming = {
        "adaptiveFormats": [{"mimeType": "audio/webm", "url": "https://g/o", "bitrate": 1}]
    }
    tube, _ = _tube(world, _answer(streamingData=streaming))
    assert tube.extract("a")["mime"] == "audio/webm"


def test_live_returns_the_hls_manifest(world: World) -> None:
    streaming = {"hlsManifestUrl": "https://g/live.m3u8", "adaptiveFormats": []}
    answer = _answer(streamingData=streaming, videoDetails={"title": "L", "isLive": True})
    tube, _ = _tube(world, answer)
    info = tube.extract("live")
    assert (info["url"], info["live"], info["duration_s"]) == ("https://g/live.m3u8", True, None)
    assert info["mime"] == "application/x-mpegURL"


@pytest.mark.parametrize(
    "answer",
    [
        _answer(playabilityStatus={"status": "UNPLAYABLE", "reason": "Video unavailable"}),
        _answer(
            streamingData={"adaptiveFormats": [{"mimeType": "audio/mp4", "signatureCipher": "s"}]}
        ),
        _answer(streamingData={}),
        NetworkError("boom", 500),
    ],
)
def test_misses(world: World, answer: Any) -> None:
    tube, _ = _tube(world, answer)
    with pytest.raises(FastPathMiss):
        tube.extract("a")
    assert not tube.cooling_down()


@pytest.mark.parametrize(
    "answer",
    [
        NetworkError("429", 429),
        _answer(
            playabilityStatus={
                "status": "LOGIN_REQUIRED",
                "reason": "Sign in to confirm you're not a bot",
            }
        ),
    ],
)
def test_rate_limit_pauses_all_requests_then_recovers(world: World, answer: Any) -> None:
    tube, clock = _tube(world, answer)
    with pytest.raises(RateLimited):
        tube.extract("a")
    assert tube.cooling_down()
    sent = len(world.http.posts)
    with pytest.raises(RateLimited):
        tube.extract("b")
    assert len(world.http.posts) == sent  # nothing sent while cooling down
    clock.now = 301
    world.http.post_routes[PLAYER_URL] = _answer()
    assert tube.extract("c")["source"] == "innertube"


def test_age_gate_is_a_miss_not_a_rate_limit(world: World) -> None:
    gate = {"status": "LOGIN_REQUIRED", "reason": "Sign in to confirm your age"}
    tube, _ = _tube(world, _answer(playabilityStatus=gate))
    with pytest.raises(FastPathMiss):
        tube.extract("a")
    assert not tube.cooling_down()  # one restricted video must not pause the rest


def test_live_without_hls_is_a_miss(world: World) -> None:
    answer = _answer(videoDetails={"title": "L", "isLive": True})  # adaptive formats only
    tube, _ = _tube(world, answer)
    with pytest.raises(FastPathMiss, match="live without an HLS"):
        tube.extract("live")


def test_no_clients_configured(world: World) -> None:
    tube, _ = _tube(world, _answer())
    with pytest.raises(FastPathMiss):
        tube.extract("a", clients=())


def test_titles_ask_without_hl_and_read_both_title_nodes(world: World) -> None:
    tube, _clock = _tube(
        world,
        {
            "responseContext": {"visitorData": "VIS2"},
            "videoDetails": {"title": "Eigener Titel"},
            "microformat": {
                "playerMicroformatRenderer": {
                    "title": {"runs": [{"text": "Mikro"}, {"text": "-Titel"}, "junk"]},
                    "ownerChannelName": "Kanal",
                }
            },
        },
    )
    assert tube.titles("abc") == Titles("Eigener Titel", "Mikro-Titel", "Kanal")
    ((url, body, headers),) = world.http.posts
    assert (url, body["videoId"]) == (PLAYER_URL, "abc")
    assert "hl" not in body["context"]["client"]
    assert "X-Goog-Visitor-Id" not in headers


@pytest.mark.parametrize(
    "answer",
    [
        NetworkError("429", 429),
        {"playabilityStatus": {"status": "LOGIN_REQUIRED"}},
        {"videoDetails": {"title": 3}, "microformat": {"playerMicroformatRenderer": {"title": []}}},
    ],
)
def test_titles_miss_without_a_cooldown(world: World, answer: Any) -> None:
    tube, _clock = _tube(world, answer)
    with pytest.raises(FastPathMiss, match="no hl"):
        tube.titles("abc")
    assert not tube.cooling_down()


def test_titles_send_nothing_while_cooling_down(world: World) -> None:
    tube, _clock = _tube(world, NetworkError("429", 429))
    with pytest.raises(RateLimited):
        tube.extract("abc")
    with pytest.raises(FastPathMiss, match="cooling down"):
        tube.titles("abc")
    assert len(world.http.posts) == 1
