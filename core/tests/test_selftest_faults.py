"""The debug-only fault switches (android/app/src/debug/python/tunedeck_selftest.py).

The device checks for C2/C3/C5/C9 rest on these: each must fail exactly the
way the real failure does, and switch fully off again.
"""

from __future__ import annotations

import importlib
import json
import sys
from collections.abc import Iterator
from pathlib import Path
from types import ModuleType

import pytest

from tests.conftest import World
from tests.test_innertube import _answer
from tunedeck_core import api
from tunedeck_core.innertube import PLAYER_URL

_DEBUG_PY = Path(__file__).resolve().parents[2] / "android/app/src/debug/python"


@pytest.fixture
def faults(world: World) -> Iterator[ModuleType]:
    """A fresh tunedeck_selftest on a configured core; every switch off after."""
    world.http.post_routes[PLAYER_URL] = _answer()
    world.configure(cookies=None)  # logged out, like the slot build
    sys.path.insert(0, str(_DEBUG_PY))
    real = dict(api.METHODS)
    try:
        mod = importlib.reload(importlib.import_module("tunedeck_selftest"))
        yield mod
        mod.history_fault(False)
    finally:
        api.METHODS.clear()
        api.METHODS.update(real)
        sys.path.remove(str(_DEBUG_PY))


def _fault(mod: ModuleType, fault: str, **params: object) -> dict[str, object]:
    state: dict[str, object] = json.loads(mod.dispatch(fault, json.dumps(params)))
    return state


def test_stream_fault_stales_only_that_video(faults: ModuleType) -> None:
    """C2: both opens of the video get a URL googlevideo refuses; others don't."""
    _fault(faults, "fault_stream", video_id="bad")
    for _ in range(2):
        url = api.call("extract_audio", {"video_id": "bad"})["url"]
        assert "expire=1000000000" in url
    assert "expire=1000000000" not in api.call("extract_audio", {"video_id": "ok"})["url"]
    _fault(faults, "fault_stream", video_id="")
    assert "expire=1000000000" not in api.call("extract_audio", {"video_id": "bad"})["url"]


def test_raise_fault_unexpected_is_internal(faults: ModuleType) -> None:
    """C9: a forced unexpected failure reaches the app as `internal`."""
    _fault(faults, "fault_raise", method="extract_audio", video_id="v", message="boom C9")
    err = api.call("extract_audio", {"video_id": "v"})["error"]
    assert err == {"code": "internal", "message": "RuntimeError: boom C9"}
    assert "url" in api.call("extract_audio", {"video_id": "w"})
    _fault(faults, "fault_raise", method="")
    assert "url" in api.call("extract_audio", {"video_id": "v"})


def test_raise_fault_extract_failed_keeps_text(faults: ModuleType) -> None:
    """C5 fallback: yt-dlp's scheduled-live text, as extract_failed."""
    text = "ERROR: [youtube] v: This live event will begin in 3 hours."
    _fault(faults, "fault_raise", method="extract_audio", code="extract_failed", message=text)
    assert api.call("extract_audio", {"video_id": "v"})["error"] == {
        "code": "extract_failed",
        "message": text,
    }


def test_raise_fault_network_is_a_network_error(faults: ModuleType) -> None:
    """C7: yt-dlp's no-connection text on a video reaches the app as `network`."""
    text = (
        "ERROR: [youtube] v: Unable to download API page: HTTPSConnection("
        "host='www.youtube.com', port=443): Failed to establish a new connection"
    )
    _fault(faults, "fault_raise", method="extract_audio", code="network", message=text)
    assert api.call("extract_audio", {"video_id": "v"})["error"] == {
        "code": "network",
        "message": text,
    }
    _fault(faults, "fault_raise", method="")


def test_history_fault_untracked_song_is_skipped(faults: ModuleType) -> None:
    """C3: logged in, a song with no playbackTracking: no KeyError, no ping."""
    assert api.call("add_history_item", {"video_id": "v"})["error"]["code"] == "not_logged_in"
    state = _fault(faults, "fault_history_untracked", on=True)
    assert state["fault_history_untracked"] is True
    assert api.call("add_history_item", {"video_id": "v"}) == {}
    assert (faults.history_songs, faults.history_pings) == (["v"], [])
    _fault(faults, "fault_history_untracked", on=False)
    assert api.call("add_history_item", {"video_id": "v"})["error"]["code"] == "not_logged_in"


def test_title_lookup_and_unknown_fault(faults: ModuleType) -> None:
    assert _fault(faults, "fault_title_lookup", on=True, tag="t") == {
        "fault_title_lookup": True,
        "tag": "t",
    }
    _fault(faults, "fault_title_lookup", on=False)
    with pytest.raises(ValueError, match="unknown fault"):
        faults.dispatch("fault_nope", "{}")
