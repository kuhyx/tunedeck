"""extract_audio through the API: InnerTube first, yt-dlp fallback, modes, cooldown."""

from __future__ import annotations

from typing import Any

from tests.conftest import FakeYtdlpError, World
from tests.test_innertube import _answer
from tests.test_innertube_audiotrack import AI_ONLY
from tunedeck_core import api
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL


def _ytdlp(world: World) -> None:
    world.ydl.extractor = lambda _y, _u, _d: {"url": "https://g/y", "ext": "m4a", "title": "Y"}


def test_extract_audio_prefers_innertube_and_logs(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer()
    _ytdlp(world)
    world.configure()
    info = api.call("extract_audio", {"video_id": "abc"})
    assert (info["source"], info["url"]) == ("innertube", "https://g/a")
    assert world.ydl.calls == []
    rec, track = [r for r in world.latency if r["event"] != "title_original"]
    assert track["event"] == "audio_track"
    assert (rec["side"], rec["event"], rec["path"], rec["video_id"]) == (
        "core",
        "extract",
        "innertube",
        "abc",
    )
    assert rec["ok"] is True
    assert rec["ms"] >= 0


def test_extract_audio_falls_back_to_ytdlp(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer(playabilityStatus={"status": "UNPLAYABLE"})
    _ytdlp(world)
    world.configure()
    info = api.call("extract_audio", {"video_id": "abc"})
    assert (info["source"], info["live"]) == ("ytdlp", False)
    extracts = [r for r in world.latency if r["event"] == "extract"]
    assert [r["path"] for r in extracts] == ["innertube", "ytdlp"]
    assert "error" in world.latency[0]


def test_extract_modes(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer(playabilityStatus={"status": "UNPLAYABLE"})
    _ytdlp(world)
    world.configure()
    miss = api.call("extract_audio", {"video_id": "abc", "mode": "fast"})
    assert miss["error"]["code"] == "extract_failed"
    assert world.ydl.calls == []  # a prefetch never starts yt-dlp
    world.http.post_routes[PLAYER_URL] = _answer()
    assert api.call("extract_audio", {"video_id": "abc", "mode": "ytdlp"})["source"] == "ytdlp"
    assert (
        api.call("extract_audio", {"video_id": "abc", "mode": "x"})["error"]["code"] == "bad_params"
    )


def test_rate_limited_prefetch_is_an_error_but_a_tap_still_plays(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = NetworkError("429", 429)
    _ytdlp(world)
    world.configure()
    err = api.call("extract_audio", {"video_id": "abc", "mode": "fast"})["error"]
    assert "rate limited" in err["message"]
    sent = len(world.http.posts)
    assert api.call("extract_audio", {"video_id": "abc"})["source"] == "ytdlp"
    assert len(world.http.posts) == sent  # cooling down: yt-dlp only


def _tracks(world: World) -> list[dict[str, Any]]:
    return [r for r in world.latency if r["event"] == "audio_track"]


def test_every_extraction_logs_its_audio_track(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer()
    _ytdlp(world)
    world.configure()
    info = api.call("extract_audio", {"video_id": "abc"})
    assert "audio_track" not in info  # logged, not part of StreamInfo
    assert info["ai_dub"] is False
    (rec,) = _tracks(world)
    assert (rec["video_id"], rec["path"], rec["ai_dub"]) == ("abc", "innertube", False)
    assert rec["chosen"]["itag"] is None
    assert rec["offered"]
    api.call("extract_audio", {"video_id": "abc", "mode": "ytdlp"})
    assert _tracks(world)[1]["path"] == "ytdlp"


def _dub_only_innertube(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer(streamingData=AI_ONLY)


def test_innertube_ai_dub_only_goes_to_ytdlp(world: World) -> None:
    _dub_only_innertube(world)
    _ytdlp(world)
    world.configure()
    info = api.call("extract_audio", {"video_id": "abc"})
    assert (info["source"], info["ai_dub"]) == ("ytdlp", False)
    assert [r["path"] for r in _tracks(world)] == ["ytdlp"]


def test_only_ai_dub_anywhere_still_plays_and_says_so(world: World) -> None:
    _dub_only_innertube(world)

    def boom(_y: Any, _u: str, _d: bool) -> dict[str, Any]:
        raise FakeYtdlpError("Sign in to confirm")

    world.ydl.extractor = boom
    world.configure()
    info = api.call("extract_audio", {"video_id": "abc"})
    assert (info["source"], info["url"], info["ai_dub"]) == ("innertube", "https://g/dub", True)
    (rec,) = _tracks(world)
    assert (rec["ai_dub"], rec["chosen"]["acont"], rec["path"]) == (
        True,
        "dubbed-auto",
        "innertube",
    )
    assert rec["offered"] == [rec["chosen"]]


def test_prefetch_never_hands_out_an_ai_dub(world: World) -> None:
    _dub_only_innertube(world)
    _ytdlp(world)
    world.configure()
    err = api.call("extract_audio", {"video_id": "abc", "mode": "fast"})["error"]
    assert "only AI-dubbed audio" in err["message"]
    assert world.ydl.calls == []
    assert _tracks(world) == []


def test_no_dub_and_ytdlp_failing_is_an_error(world: World) -> None:
    world.http.post_routes[PLAYER_URL] = _answer(playabilityStatus={"status": "UNPLAYABLE"})

    def boom(_y: Any, _u: str, _d: bool) -> dict[str, Any]:
        raise FakeYtdlpError("Video unavailable")

    world.ydl.extractor = boom
    world.configure()
    assert api.call("extract_audio", {"video_id": "abc"})["error"]["code"] == "extract_failed"
    assert _tracks(world) == []
