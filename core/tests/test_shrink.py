"""downloads_shrink: every download over the limit is re-encoded by the host hook."""

from __future__ import annotations

import json
import shutil
import struct
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import pytest

from tests.conftest import FIXTURES, World
from tunedeck_core import api, shrink, tagging

PAD = 4000  # a `free` box: the fixture is 801 bytes, the "encoded" copy stays that


def _padded() -> bytes:
    return (
        (FIXTURES / "silence.m4a").read_bytes() + struct.pack(">I4s", 8 + PAD, b"free") + bytes(PAD)
    )


@pytest.fixture
def calls(world: World, monkeypatch: pytest.MonkeyPatch) -> list[tuple[str, str, int, int, int]]:
    monkeypatch.setattr(shrink, "LIMIT_BYTES", 2000)
    seen: list[tuple[str, str, int, int, int]] = []

    def encode(src: str, dst: str, bitrate: int, rate: int, channels: int) -> bool:
        seen.append((src, dst, bitrate, rate, channels))
        shutil.copy(FIXTURES / "silence.m4a", dst)
        return True

    world.shrink = encode
    world.configure(youtube_available=False)
    return seen


def _download(world: World, name: str, body: bytes) -> str:
    url = f"https://cdn/{name}"
    world.http.routes[url] = body
    episode = {"guid": name, "feed_url": "https://f", "title": "Ep " + name, "audio_url": url}
    job = api.call("download_start", {"source": "rss", "episode": episode})
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert done["state"] == "done", done
    return str(done["path"])


def _index(world: World) -> dict[str, dict[str, Any]]:
    items = json.loads((world.tmp / "state" / "downloads.json").read_text())
    return {i["path"]: i for i in items}


def test_plan_fits_the_long_podcast_under_the_limit() -> None:
    chosen = shrink.plan(8673, 30_000)  # the 2.4 h Sarah Paine episode, a cover
    assert chosen == shrink.Plan(8800, 16_000, 1)
    assert chosen.bitrate / 8 * 8673 + 30_000 < shrink.LIMIT_BYTES
    assert shrink.plan(900, 50_000) == shrink.Plan(85_600, 48_000, 2)  # a 15 min song
    assert shrink.plan(20 * 3600, 0).bitrate == shrink.MIN_BPS
    assert shrink.plan(60, 0).bitrate == shrink.MAX_BPS


def test_files_that_can_fit_go_first_biggest_first() -> None:
    lenin = shrink.rank(609_860_197, 10.5 * 3600)  # stays over 10 MB even at 6 kbps
    paine = shrink.rank(140_523_603, 8673)
    song = shrink.rank(12_000_000, 300)
    unknown = shrink.rank(11_000_000, None)  # tried early: its encode fails fast
    assert sorted([lenin, song, unknown, paine], reverse=True) == [paine, song, unknown, lenin]


def test_a_big_download_is_replaced_in_place(world: World, calls: list[Any]) -> None:
    path = _download(world, "a.m4a", _padded())
    assert len(calls) == 1
    src, dst, bitrate, _rate, _channels = calls[0]
    assert (src, dst) == (path, path + ".shrink")
    assert bitrate == shrink.MAX_BPS  # 0.18 s of audio
    assert Path(path).stat().st_size < len(_padded())
    assert not Path(dst).exists()
    assert tagging.read_m4a(Path(path))["title"] == "Ep a.m4a"  # tags copied over
    entry = _index(world)[path]
    assert entry["shrunk_from"] > PAD  # the original's size without its tag box
    assert entry["shrink_error"] is None
    assert world.files_changed >= 1
    assert [r["outcome"] for r in world.latency if r.get("event") == "shrink"] == ["ok"]
    # Done once: a later pass leaves it alone.
    assert api.call("downloads_shrink", {}) == {"started": True}
    assert len(calls) == 1


def test_a_small_download_is_left_alone(world: World, calls: list[Any]) -> None:
    path = _download(world, "s.m4a", (FIXTURES / "silence.m4a").read_bytes())
    assert calls == []
    assert "shrunk_from" not in _index(world)[path]


def test_an_mp3_becomes_m4a_and_its_shared_copy_goes(world: World, calls: list[Any]) -> None:
    old = _download(world, "b.mp3", _padded())
    new = str(Path(old).with_suffix(".m4a"))
    assert len(calls) == 1
    assert not Path(old).exists()
    assert Path(new).is_file()
    assert list(_index(world)) == [new]
    assert [old] in world.exports_deleted
    assert [i["path"] for i in api.call("downloads_list", {})["items"]] == [new]


def test_a_failure_is_recorded_and_not_retried(world: World, calls: list[Any]) -> None:
    def broken(*args: Any) -> bool:
        calls.append(args)
        return False

    world.shrink = broken
    world.configure(youtube_available=False)
    path = _download(world, "c.m4a", _padded())
    assert Path(path).stat().st_size > len(_padded())  # untouched: still tagged, still big
    assert not Path(path + ".shrink").exists()
    assert "encoder failed" in _index(world)[path]["shrink_error"]
    api.call("downloads_shrink", {})
    assert len(calls) == 1


def test_without_a_host_hook_nothing_starts(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("downloads_shrink", {}) == {"started": False}


def test_workers_side_by_side_never_take_the_same_file(world: World, calls: list[Any]) -> None:
    """WORKERS threads share the pass: each file is encoded once, and the pass ends."""
    world.shrink = None  # no pass while the downloads land
    world.configure(youtube_available=False)
    paths = [_download(world, f"{n}.m4a", _padded()) for n in "abcdef"]
    threads: list[threading.Thread] = []
    gate = threading.Barrier(2, timeout=5)

    def encode(src: str, dst: str, bitrate: int, rate: int, channels: int) -> bool:
        if len(calls) < 2:
            gate.wait()  # the first two encodes overlap, so two workers truly run at once
        calls.append((src, dst, bitrate, rate, channels))
        shutil.copy(FIXTURES / "silence.m4a", dst)
        return True

    def spawn(fn: Any) -> None:
        threads.append(threading.Thread(target=fn))
        threads[-1].start()

    world.shrink = encode
    config = {
        "state_dir": str(world.tmp / "state"),
        "downloads_dir": str(world.tmp / "music"),
        "youtube_available": False,
    }
    api.configure(config, deps=world.deps().replace(lookup_spawn=spawn))
    monkey = pytest.MonkeyPatch()
    monkey.setattr(shrink, "WORKERS", 2)
    try:
        assert api.call("downloads_shrink", {}) == {"started": True}
        for t in threads:
            t.join(10)
    finally:
        monkey.undo()
    assert sorted(c[0] for c in calls) == sorted(paths)
    assert all(_index(world)[p]["shrunk_from"] for p in paths)
    assert api.call("downloads_shrink", {}) == {"started": True}  # the pass ended
    for t in threads:
        t.join(10)
    assert len(calls) == len(paths)  # nothing is encoded twice


class _FailingPc(BaseHTTPRequestHandler):
    """A PC encoder that answers /health and reports every job failed."""

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        del format, args

    def do_GET(self) -> None:
        body = b'{"ok": true}' if self.path == "/health" else b'{"have": 0, "state": "failed"}'
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def _holds(world: World) -> list[bool]:
    seen: list[bool] = []
    api.configure(
        {
            "state_dir": str(world.tmp / "state"),
            "downloads_dir": str(world.tmp / "music"),
            "youtube_available": False,
        },
        deps=world.deps().replace(shrink_hold=seen.append),
    )
    return seen


def test_an_unreachable_pc_leaves_the_encode_to_the_phone(world: World, calls: list[Any]) -> None:
    holds = _holds(world)
    api.call("settings_set", {"encoder_url": "http://127.0.0.1:9", "encoder_token": "t"})
    _download(world, "p.m4a", _padded())
    assert len(calls) == 1
    assert holds == [True, False]
    record = next(r for r in world.latency if r.get("event") == "shrink")
    assert (record["outcome"], record["on"]) == ("ok", "phone")


def test_a_job_the_pc_fails_is_encoded_on_the_phone(world: World, calls: list[Any]) -> None:
    pc = ThreadingHTTPServer(("127.0.0.1", 0), _FailingPc)
    threading.Thread(target=pc.serve_forever, daemon=True).start()
    try:
        _holds(world)
        url = f"http://127.0.0.1:{pc.server_address[1]}"
        api.call("settings_set", {"encoder_url": url, "encoder_token": "t"})
        path = _download(world, "q.m4a", _padded())
    finally:
        pc.shutdown()
        pc.server_close()
    assert len(calls) == 1
    assert _index(world)[path]["shrink_error"] is None
