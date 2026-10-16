"""ytdlp_update: checksummed master zipapp install, and the yt-dlp lock."""

from __future__ import annotations

import hashlib
import json
import threading
import time
from pathlib import Path
from typing import Any

import pytest

from tests.conftest import World
from tunedeck_core import api
from tunedeck_core import ytdlp_runtime as rt
from tunedeck_core.errors import NetworkError
from tunedeck_core.rwlock import SharedExclusiveLock
from tunedeck_core.ytdlp_update import MASTER_RELEASE_API, expected_sha256

BLOB = b"PK-zipapp"


def _release(tag: str, *, sums: bool = True) -> dict[str, Any]:
    assets = [
        {"name": "yt-dlp.exe", "browser_download_url": "https://gh/exe"},
        {"name": "yt-dlp", "browser_download_url": "https://gh/zipapp"},
    ]
    if sums:
        assets.append({"name": "SHA2-256SUMS", "browser_download_url": "https://gh/sums"})
    return {"tag_name": tag, "assets": assets}


def _serve(world: World, tag: str, digest: str | None = None) -> None:
    digest = digest or hashlib.sha256(BLOB).hexdigest()
    world.http.routes[MASTER_RELEASE_API] = json.dumps(_release(tag)).encode()
    world.http.routes["https://gh/zipapp"] = BLOB
    world.http.routes["https://gh/sums"] = f"{'0' * 64}  yt-dlp.exe\n{digest}  yt-dlp\n".encode()


def test_ytdlp_update(world: World, tmp_path: Path) -> None:
    zipapp = tmp_path / "files" / "yt-dlp"
    _serve(world, "2026.10.15.1")
    world.configure(ytdlp_path=str(zipapp))
    assert api.call("ytdlp_update", {}) == {"version": "2026.10.15.1", "updated": False}
    _serve(world, "2026.10.16.9")
    assert api.call("ytdlp_update", {}) == {"version": "2026.10.15.1", "updated": True}
    assert zipapp.read_bytes() == BLOB
    assert world.load_calls == [str(zipapp), str(zipapp)]


def test_ytdlp_update_rejects_checksum_mismatch(world: World, tmp_path: Path) -> None:
    zipapp = tmp_path / "files" / "yt-dlp"
    zipapp.parent.mkdir(parents=True)
    zipapp.write_bytes(b"old")
    _serve(world, "2026.10.16.9", digest="f" * 64)
    world.configure(ytdlp_path=str(zipapp))
    err = api.call("ytdlp_update", {})["error"]
    assert err["code"] == "network"
    assert "SHA2-256 mismatch" in err["message"]
    assert zipapp.read_bytes() == b"old"
    assert not zipapp.with_name("yt-dlp.new").exists()


def test_ytdlp_update_edge_cases(world: World) -> None:
    world.configure(ytdlp_path=None)
    assert api.call("ytdlp_update", {}) == {"version": "2026.10.15.1", "updated": False}
    world.configure(ytdlp_path="/x/yt-dlp")
    world.http.routes[MASTER_RELEASE_API] = b'{"tag_name": "t", "assets": []}'
    assert api.call("ytdlp_update", {})["error"]["code"] == "network"
    world.http.routes[MASTER_RELEASE_API] = json.dumps(_release("t", sums=False)).encode()
    assert "SHA2-256SUMS" in api.call("ytdlp_update", {})["error"]["message"]
    world.http.routes[MASTER_RELEASE_API] = b"[]"
    assert api.call("ytdlp_update", {})["error"]["code"] == "network"


def test_expected_sha256_formats() -> None:
    assert expected_sha256("ABC *yt-dlp\n") == "abc"
    assert expected_sha256("\nbad\nabc  yt-dlp") == "abc"
    with pytest.raises(NetworkError, match="lists no"):
        expected_sha256("abc  yt-dlp.exe\n")


def test_logger_routes_warnings() -> None:
    logger = object()
    opts = rt.build_options(rt.YtdlpConfig(logger=logger), "x")
    assert opts["logger"] is logger
    assert opts["no_warnings"] is False
    assert "logger" not in rt.build_options(rt.YtdlpConfig(), "x")


def test_writer_waits_for_readers_and_blocks_new_ones() -> None:
    lock = SharedExclusiveLock()
    order: list[str] = []
    reading = threading.Event()
    release = threading.Event()

    def reader() -> None:
        with lock.shared():
            order.append("read")
            reading.set()
            release.wait(5)
        order.append("read-done")

    def writer() -> None:
        with lock.exclusive():
            order.append("write")

    def late_reader() -> None:
        with lock.shared():
            order.append("late-read")

    first = threading.Thread(target=reader)
    first.start()
    reading.wait(5)
    w = threading.Thread(target=writer)
    w.start()
    while not lock._writers_waiting:
        time.sleep(0.001)
    late = threading.Thread(target=late_reader)
    late.start()
    time.sleep(0.02)
    assert order == ["read"]
    release.set()
    for t in (first, w, late):
        t.join(5)
    assert order.index("write") < order.index("late-read")
    with lock.exclusive(), pytest.raises(RuntimeError):
        raise RuntimeError
    with lock.shared():
        pass
