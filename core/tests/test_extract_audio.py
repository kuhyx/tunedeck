"""extract_audio through the API: InnerTube first, yt-dlp fallback, modes, cooldown."""

from __future__ import annotations

from tests.conftest import World
from tests.test_innertube import _answer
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
    (rec,) = world.latency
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
    assert [r["path"] for r in world.latency] == ["innertube", "ytdlp"]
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
