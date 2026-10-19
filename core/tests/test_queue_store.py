"""queue_get / queue_set: the player's queue snapshot as queue.json."""

from __future__ import annotations

import json

from tests.conftest import World
from tunedeck_core import api

SNAP = {
    "items": [{"type": "youtube", "track": {"video_id": "v1", "title": "Ein"}}],
    "index": 0,
    "position_us": 1500000,
    "radio_tag": "RDAMVMv1",
}


def test_empty_until_set_and_needs_no_youtube(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("queue_get", {}) == {"snapshot": None}
    assert api.call("queue_set", {"snapshot": SNAP}) == {}
    assert api.call("queue_get", {}) == {"snapshot": SNAP}


def test_snapshot_persists_across_cores_and_is_replaced(world: World) -> None:
    world.configure()
    api.call("queue_set", {"snapshot": SNAP})
    world.configure()
    assert api.call("queue_get", {}) == {"snapshot": SNAP}
    other = {**SNAP, "index": 3, "radio_tag": None}
    api.call("queue_set", {"snapshot": other})
    assert api.call("queue_get", {}) == {"snapshot": other}
    saved = json.loads((world.tmp / "state" / "queue.json").read_text(encoding="utf-8"))
    assert saved == other


def test_bad_snapshot_is_rejected_and_keeps_the_old_one(world: World) -> None:
    world.configure()
    api.call("queue_set", {"snapshot": SNAP})
    for bad in ({}, {"snapshot": None}, {"snapshot": [1]}, {"snapshot": "x"}):
        assert api.call("queue_set", bad)["error"]["code"] == "bad_params", bad
    assert api.call("queue_get", {}) == {"snapshot": SNAP}


def test_broken_file_reads_as_no_snapshot(world: World) -> None:
    state = world.tmp / "state"
    state.mkdir()
    (state / "queue.json").write_text("{not json")
    world.configure()
    assert api.call("queue_get", {}) == {"snapshot": None}
    (state / "queue.json").write_text("[1, 2]")
    assert api.call("queue_get", {}) == {"snapshot": None}
