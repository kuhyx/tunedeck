"""A visitor id YouTube turned away: `/player` says OK, every stream answers 403."""

from __future__ import annotations

from collections.abc import Mapping
from typing import Any

import pytest

from tests.conftest import World
from tunedeck_core import api
from tunedeck_core.innertube import PLAYER_URL, FastPathMiss, Innertube
from tunedeck_core.innertube_visitor import RENEW_S


class Youtube:
    """Hands out visitors V1, V2, ...; streams of the `bad` ones answer 403."""

    def __init__(self, *bad: str) -> None:
        self.bad = bad
        self.visitors = 0
        self.asked: list[str | None] = []
        self.now = 0.0

    def player(self, body: Mapping[str, Any], _headers: Mapping[str, str]) -> dict[str, Any]:
        visitor = body["context"]["client"].get("visitorData")
        self.asked.append(visitor)
        if visitor is None:
            self.visitors += 1
            visitor = f"V{self.visitors}"
        audio = {"mimeType": "audio/mp4", "url": f"https://g/{visitor}", "bitrate": 1}
        return {
            "responseContext": {"visitorData": visitor},
            "playabilityStatus": {"status": "OK"},
            "videoDetails": {"title": "Song", "lengthSeconds": "9"},
            "streamingData": {"adaptiveFormats": [audio]},
        }

    def status(self, url: str, _headers: Mapping[str, str]) -> int:
        return 403 if url.rsplit("/", 1)[1] in self.bad else 206

    def tube(self, world: World) -> Innertube:
        world.http.post_routes[PLAYER_URL] = self.player
        return Innertube(world.http.post, clock=lambda: self.now, probe=self.status)


def test_a_rejected_visitor_is_replaced_and_the_new_one_kept(world: World) -> None:
    yt = Youtube("V1")
    tube = yt.tube(world)
    assert tube.extract("a", playable=True)["url"] == "https://g/V2"
    assert tube.extract("b", playable=True)["url"] == "https://g/V2"
    assert yt.asked == [None, None, "V2"]


def test_all_visitors_rejected_is_a_miss_with_one_new_visitor_a_minute(world: World) -> None:
    yt = Youtube("V1", "V2")
    tube = yt.tube(world)
    for _ in range(2):
        with pytest.raises(FastPathMiss, match="403"):
            tube.extract("a", playable=True)
    assert yt.visitors == 2
    yt.now = RENEW_S
    assert tube.extract("a", playable=True)["url"] == "https://g/V3"


def test_only_a_playable_extract_probes(world: World) -> None:
    assert Youtube("V1").tube(world).extract("a")["url"] == "https://g/V1"


def test_songs_asked_for_together_share_the_new_visitor(world: World) -> None:
    yt = Youtube("V1")
    tube = yt.tube(world)
    tube.extract("warm")
    nested: list[str] = []

    def status(url: str, headers: Mapping[str, str]) -> int:
        if not nested:  # a second song goes through while the first is being probed
            nested.append("")
            nested[0] = tube.extract("b", playable=True)["url"]
        return yt.status(url, headers)

    tube._probe = status
    assert tube.extract("a", playable=True)["url"] == "https://g/V2"
    assert (nested, yt.visitors) == (["https://g/V2"], 2)


def test_a_late_answer_does_not_bring_a_dropped_visitor_back(world: World) -> None:
    yt = Youtube("V1")
    tube = yt.tube(world)
    tube.extract("warm")

    def slow(body: Mapping[str, Any], headers: Mapping[str, str]) -> dict[str, Any]:
        answer = yt.player(body, headers)
        world.http.post_routes[PLAYER_URL] = yt.player
        assert tube.extract("b", playable=True)["url"] == "https://g/V2"
        return answer

    world.http.post_routes[PLAYER_URL] = slow
    tube.extract("a")
    assert tube.extract("c", playable=True)["url"] == "https://g/V2"
    assert yt.visitors == 2


def test_a_tap_goes_to_ytdlp_when_every_stream_is_rejected(world: World) -> None:
    yt = Youtube()
    world.http.post_routes[PLAYER_URL] = yt.player
    world.http.statuses = {f"https://g/V{n}": 403 for n in range(1, 4)}
    world.ydl.extractor = lambda _y, _u, _d: {"url": "https://g/y", "ext": "m4a", "title": "Y"}
    world.configure()
    assert api.call("extract_audio", {"video_id": "abc"})["url"] == "https://g/y"
    paths = [(e["path"], "error" in e) for e in world.latency if e["event"] == "extract"]
    assert paths == [("innertube", True), ("ytdlp", False)]
