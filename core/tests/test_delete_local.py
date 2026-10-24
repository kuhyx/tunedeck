"""delete_local, the download date (added_at), on-disk sizes and the saved Downloads view."""

from __future__ import annotations

import json
import os
import time
from pathlib import Path
from typing import Any

from tests.conftest import World
from tunedeck_core import api

EPISODE = {"guid": "g", "feed_url": "https://f", "title": "Ep", "audio_url": "https://cdn/1.mp3"}


def _episode(world: World, guid: str, body: bytes) -> str:
    url = f"https://cdn/{guid}.mp3"
    world.http.routes[url] = body
    job = api.call(
        "download_start",
        {"source": "rss", "episode": {**EPISODE, "guid": guid, "title": guid, "audio_url": url}},
    )
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert done["state"] == "done", done
    return str(done["path"])


def _items(world: World) -> dict[str, dict[str, Any]]:
    del world
    return {i["path"]: i for i in api.call("downloads_list", {})["items"]}


def _index(world: World) -> list[dict[str, Any]]:
    data: list[dict[str, Any]] = json.loads((world.tmp / "state" / "downloads.json").read_text())
    return data


def test_list_reports_size_bytes_and_added_at(world: World) -> None:
    world.configure(youtube_available=False)
    before = int(time.time())
    path = _episode(world, "a", b"x" * 1234)
    foreign = world.tmp / "music" / "memo.mp3"
    foreign.write_bytes(b"y" * 77)
    os.utime(foreign, (1_600_000_000, 1_600_000_000))

    items = _items(world)
    assert items[path]["size_bytes"] == 1234
    assert before <= items[path]["added_at"] <= int(time.time())
    assert items[str(foreign)]["size_bytes"] == 77
    assert items[str(foreign)]["added_at"] == 1_600_000_000


def test_old_entries_backfill_added_at_from_mtime_once(world: World) -> None:
    world.configure(youtube_available=False)
    path = _episode(world, "a", b"x" * 10)
    entries = _index(world)
    del entries[0]["added_at"]
    (world.tmp / "state" / "downloads.json").write_text(json.dumps(entries))
    os.utime(path, (1_500_000_000, 1_500_000_000))

    assert _items(world)[path]["added_at"] == 1_500_000_000
    assert _index(world)[0]["added_at"] == 1_500_000_000  # persisted
    os.utime(path, (1_700_000_000, 1_700_000_000))  # e.g. an audit swap
    assert _items(world)[path]["added_at"] == 1_500_000_000


def test_update_keeps_added_at_and_never_stores_size(world: World) -> None:
    world.configure(youtube_available=False)
    path = _episode(world, "a", b"x" * 10)
    listed = _items(world)[path]
    from tunedeck_core import api as core_api  # noqa: PLC0415 - reach the live core

    core = core_api._core
    assert core is not None
    core.downloads.update({**listed, "title": "Retitled"})
    stored = _index(world)[0]
    assert stored["title"] == "Retitled"
    assert stored["added_at"] == listed["added_at"]
    assert "size_bytes" not in stored


def test_delete_local_removes_files_entries_and_sidecar(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)
    b = _episode(world, "b", b"x" * 50)
    keep = _episode(world, "c", b"x" * 7)
    foreign = world.tmp / "music" / "memo.mp3"
    foreign.write_bytes(b"y" * 30)

    result = api.call("delete_local", {"paths": [a, b, str(foreign)]})

    assert result == {"deleted": 3, "freed_bytes": 180}
    assert not Path(a).exists()
    assert not Path(b).exists()
    assert not foreign.exists()
    assert list(_items(world)) == [keep]
    assert [e["path"] for e in _index(world)] == [keep]


def test_delete_local_drops_youtube_sponsor_sidecar(world: World) -> None:
    world.configure(youtube_available=False)
    music = world.tmp / "music"
    music.mkdir(parents=True)
    track = music / "vid1.m4a"
    track.write_bytes(b"z" * 40)
    sidecar = music / "vid1.sponsor.json"
    sidecar.write_text("[]")
    (world.tmp / "state").mkdir(parents=True)
    (world.tmp / "state" / "downloads.json").write_text(
        json.dumps([{"path": str(track), "title": "T", "source": "youtube", "video_id": "vid1"}])
    )

    assert api.call("delete_local", {"paths": [str(track)]}) == {"deleted": 1, "freed_bytes": 40}
    assert not sidecar.exists()


def test_delete_local_already_gone_file_frees_nothing(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)
    Path(a).unlink()

    assert api.call("delete_local", {"paths": [a]}) == {"deleted": 0, "freed_bytes": 0}
    assert _index(world) == []


def test_delete_local_refuses_anything_outside_the_listing(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)
    outside = world.tmp / "elsewhere.mp3"
    outside.write_bytes(b"keep me")
    sidecar = world.tmp / "music" / "vid.sponsor.json"
    sidecar.write_text("[]")
    escape = str(world.tmp / "music" / ".." / "elsewhere.mp3")
    link = world.tmp / "music" / "link.mp3"
    link.symlink_to(outside)

    for bad in (str(outside), escape, str(sidecar), str(link), "relative.mp3"):
        result = api.call("delete_local", {"paths": [a, bad]})
        assert result["error"]["code"] == "bad_params", (bad, result)
    assert Path(a).exists()  # all-or-nothing: the good path survived too
    assert outside.read_bytes() == b"keep me"
    assert sidecar.exists()


def test_delete_local_params(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("delete_local", {"paths": []})["error"]["code"] == "bad_params"
    assert api.call("delete_local", {})["error"]["code"] == "bad_params"
    assert api.call("delete_local", {"paths": "x"})["error"]["code"] == "bad_params"


def test_downloads_view_round_trip(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("downloads_view_get", {}) == {"view": None}
    view = {"query": "size>10M", "sort": "size", "desc": True, "kinds": ["podcast"]}
    assert api.call("downloads_view_set", {"view": view}) == {}
    assert api.call("downloads_view_get", {}) == {"view": view}
    assert api.call("downloads_view_set", {"view": "x"})["error"]["code"] == "bad_params"
    (world.tmp / "state" / "downloads_view.json").write_text("{broken")
    assert api.call("downloads_view_get", {}) == {"view": None}


def test_delete_local_also_deletes_shared_copies_and_counts_them(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)
    gone = _episode(world, "b", b"x" * 50)
    Path(gone).unlink()  # its Music/tunedeck/ copy may still be there
    world.export_bytes = {a: 100, gone: 50}

    result = api.call("delete_local", {"paths": [a, gone, a]})

    assert result == {"deleted": 1, "freed_bytes": 100 + 100 + 50}
    assert world.exports_deleted == [[a, gone]]  # once, deduped, already-gone included


def test_delete_local_bad_path_never_touches_shared_copies(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)

    result = api.call("delete_local", {"paths": [a, str(world.tmp / "elsewhere.mp3")]})

    assert result["error"]["code"] == "bad_params"
    assert world.exports_deleted == []


def test_delete_local_survives_a_failing_shared_copy_delete(world: World) -> None:
    world.configure(youtube_available=False)
    a = _episode(world, "a", b"x" * 100)
    world.export_error = RuntimeError("MediaStore said no")

    assert api.call("delete_local", {"paths": [a]}) == {"deleted": 1, "freed_bytes": 100}
    assert not Path(a).exists()
    assert _index(world) == []
