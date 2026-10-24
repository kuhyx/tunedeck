"""position_get / position_set: per-item resume points in positions.json."""

from __future__ import annotations

import json

import pytest

from tests.conftest import World
from tunedeck_core import api
from tunedeck_core import handlers_prefs as prefs


def test_unknown_key_has_no_position_and_needs_no_youtube(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("position_get", {"key": "rss:g1"}) == {"position_ms": None}
    assert api.call("position_set", {"key": "rss:g1", "position_ms": 323000}) == {}
    assert api.call("position_get", {"key": "rss:g1"}) == {"position_ms": 323000}


def test_positions_persist_across_cores_per_key(world: World) -> None:
    world.configure()
    api.call("position_set", {"key": "rss:g1", "position_ms": 1000})
    api.call("position_set", {"key": "yt:v1", "position_ms": 2000})
    api.call("position_set", {"key": "rss:g1", "position_ms": 1500})
    world.configure()
    assert api.call("position_get", {"key": "rss:g1"}) == {"position_ms": 1500}
    assert api.call("position_get", {"key": "yt:v1"}) == {"position_ms": 2000}
    saved = json.loads((world.tmp / "state" / "positions.json").read_text(encoding="utf-8"))
    assert saved == {"yt:v1": 2000, "rss:g1": 1500}


def test_null_or_zero_clears(world: World) -> None:
    world.configure()
    for clear in (None, 0):
        api.call("position_set", {"key": "rss:g1", "position_ms": 9000})
        assert api.call("position_set", {"key": "rss:g1", "position_ms": clear}) == {}
        assert api.call("position_get", {"key": "rss:g1"}) == {"position_ms": None}
    # Clearing a key that was never stored is fine too.
    assert api.call("position_set", {"key": "nope"}) == {}


def test_bad_params_are_rejected(world: World) -> None:
    world.configure()
    assert api.call("position_get", {})["error"]["code"] == "bad_params"
    for bad in (
        {"position_ms": 1},
        {"key": "", "position_ms": 1},
        {"key": "k", "position_ms": -1},
        {"key": "k", "position_ms": "5"},
        {"key": "k", "position_ms": True},
    ):
        assert api.call("position_set", bad)["error"]["code"] == "bad_params", bad


def test_oldest_entries_are_dropped_past_the_cap(
    world: World, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(prefs, "MAX_POSITIONS", 3)
    world.configure()
    for i in range(4):
        api.call("position_set", {"key": f"k{i}", "position_ms": 1000 + i})
    api.call("position_set", {"key": "k1", "position_ms": 5000})  # refreshed: kept
    api.call("position_set", {"key": "k4", "position_ms": 1004})
    kept = [
        k
        for k in ("k0", "k1", "k2", "k3", "k4")
        if api.call("position_get", {"key": k})["position_ms"]
    ]
    assert kept == ["k1", "k3", "k4"]


def test_broken_file_reads_as_no_positions(world: World) -> None:
    state = world.tmp / "state"
    state.mkdir()
    (state / "positions.json").write_text("[1]")
    world.configure()
    assert api.call("position_get", {"key": "k"}) == {"position_ms": None}
    assert api.call("position_set", {"key": "k", "position_ms": 7}) == {}
    assert api.call("position_get", {"key": "k"}) == {"position_ms": 7}
