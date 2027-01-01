"""audit_downloads failure paths: disk errors, yt-dlp bot checks, the run-once marker."""

from __future__ import annotations

import json
import shutil
from typing import Any

import pytest

from tests.conftest import FakeYDL, FakeYtdlpError, World
from tests.test_audit_downloads import Lib, _counts, _multi
from tunedeck_core import api

MARKER = "audit_v1.done"


def test_disk_error_while_swapping_fails_only_that_track(
    world: World, monkeypatch: pytest.MonkeyPatch
) -> None:
    lib = Lib(world, _multi(5555))

    def full(*_args: Any) -> None:
        raise OSError(28, "No space left on device")

    monkeypatch.setattr(shutil, "move", full)
    assert api.call("audit_downloads", {"once": True}) == _counts()
    assert lib.song.read_bytes() == lib.before
    (event,) = [r for r in world.latency if r["event"] == "audit"]
    assert (event["outcome"], event["error"]) == (
        "failed",
        "internal: [Errno 28] No space left on device",
    )
    assert [p.name for p in lib.song.parent.iterdir() if p.suffix == ".audit"] == []
    assert (world.tmp / "state" / MARKER).is_file()  # per-track failures do not block it


def test_ytdlp_bot_check_stops_the_pass(world: World) -> None:
    lib = Lib(world, [])
    rows = json.loads(lib.index.read_text())
    second = world.tmp / "music" / "two.m4a"
    second.write_bytes(lib.before)
    rows.append(rows[0] | {"path": str(second), "video_id": "two"})
    lib.index.write_text(json.dumps(rows))

    def bot(_y: FakeYDL, _u: str, _d: bool) -> dict[str, Any]:
        msg = "Sign in to confirm you're not a bot"
        raise FakeYtdlpError(msg)

    world.ydl.extractor = bot
    assert api.call("audit_downloads", {"once": True}) == _counts(checked=2)
    assert lib.outcomes() == ["failed", "failed"]
    # The first track only (with the login, then without it), never the second.
    assert {url for url, _ in world.ydl.calls} == {"https://www.youtube.com/watch?v=vid"}
    assert not (world.tmp / "state" / MARKER).exists()
