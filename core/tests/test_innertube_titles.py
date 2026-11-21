"""InnerTube `titles`: one `/player` request without `hl`, no cooldown on a miss."""

from __future__ import annotations

from typing import Any

import pytest

from tests.conftest import World
from tests.test_innertube import _tube
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL, FastPathMiss, RateLimited, Titles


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
