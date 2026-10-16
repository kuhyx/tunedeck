"""sponsor_segments: hashed-prefix lookup, caches, sidecar next to downloads."""

from __future__ import annotations

import hashlib
import json
import shutil
from typing import Any

import pytest
import requests

from tests.conftest import FIXTURES, FakeYDL, World
from tunedeck_core import api, http, sponsorblock
from tunedeck_core.errors import NetworkError

VID = "dQw4w9WgXcQ"
PREFIX = hashlib.sha256(VID.encode()).hexdigest()[:4]
URL = sponsorblock.API.format(PREFIX)


def _seg(category: str, action: str, start: float, end: float, uuid: str) -> dict[str, Any]:
    return {"category": category, "actionType": action, "segment": [start, end], "UUID": uuid}


def _answer(*segments: object, video_id: str = VID) -> bytes:
    other = {"videoID": "other", "hash": "x", "segments": [_seg("sponsor", "skip", 1, 2, "o")]}
    return json.dumps([other, {"videoID": video_id, "segments": list(segments)}]).encode()


def test_fetches_by_hash_prefix_and_filters_to_the_video(world: World) -> None:
    chapter = _seg("chapter", "chapter", 0, 60, "c") | {"description": "Intro talk"}
    world.http.routes[URL] = _answer(
        _seg("sponsor", "skip", 30.5, 61.25, "s1"),
        chapter,
        _seg("bogus", "skip", 1, 2, "unknown-category"),
        {"category": "intro", "actionType": "skip", "segment": ["x"], "UUID": "bad"},
        {"category": "intro", "actionType": "skip", "segment": ["a", "b"]},
        "not-a-dict",
    )
    world.configure()
    result = api.call("sponsor_segments", {"video_id": VID})
    assert result == {
        "segments": [
            {
                "category": "chapter",
                "action_type": "chapter",
                "start_s": 0.0,
                "end_s": 60.0,
                "uuid": "c",
                "description": "Intro talk",
            },
            {
                "category": "sponsor",
                "action_type": "skip",
                "start_s": 30.5,
                "end_s": 61.25,
                "uuid": "s1",
                "description": None,
            },
        ]
    }
    (url, params) = world.http.requests[0]
    assert url == URL
    assert params is not None
    assert json.loads(params["categories"]) == list(sponsorblock.CATEGORIES)
    assert json.loads(params["actionTypes"]) == ["skip", "mute", "full", "poi", "chapter"]
    assert len(sponsorblock.CATEGORIES) == 11
    # Second call comes from the in-memory cache.
    assert api.call("sponsor_segments", {"video_id": VID}) == result
    assert len(world.http.requests) == 1


def test_404_is_no_segments_and_is_cached(world: World) -> None:
    world.http.routes[URL] = NetworkError("404 Client Error", status=404)
    world.configure()
    assert api.call("sponsor_segments", {"video_id": VID}) == {"segments": []}
    assert api.call("sponsor_segments", {"video_id": VID}) == {"segments": []}
    assert len(world.http.requests) == 1


def test_network_failure_is_network_and_not_cached(world: World) -> None:
    world.http.routes[URL] = NetworkError("boom", status=503)
    world.configure()
    assert api.call("sponsor_segments", {"video_id": VID})["error"]["code"] == "network"
    world.http.routes[URL] = b"{}"
    assert api.call("sponsor_segments", {"video_id": VID})["error"]["code"] == "network"
    world.http.routes[URL] = b"garbage"
    assert api.call("sponsor_segments", {"video_id": VID})["error"]["code"] == "network"
    world.http.routes[URL] = _answer(video_id="someone-else")
    assert api.call("sponsor_segments", {"video_id": VID}) == {"segments": []}
    assert len(world.http.requests) == 4


def test_gated_and_validated(world: World) -> None:
    world.configure(youtube_available=False)
    err = api.call("sponsor_segments", {"video_id": VID})["error"]
    assert err["code"] == "youtube_unavailable"
    assert world.http.requests == []
    world.configure()
    for bad in ({}, {"video_id": "../etc/passwd"}, {"video_id": "a" * 65}):
        assert api.call("sponsor_segments", bad)["error"]["code"] == "bad_params"


def test_sidecar_beats_network_and_corrupt_sidecar_is_ignored(world: World) -> None:
    music = world.tmp / "music"
    music.mkdir()
    side = music / f"{VID}.sponsor.json"
    stored = [{"category": "intro", "action_type": "skip", "start_s": 0.0, "end_s": 5.0}]
    side.write_text(json.dumps(stored))
    world.configure()
    assert api.call("sponsor_segments", {"video_id": VID}) == {"segments": stored}
    assert world.http.requests == []
    world.configure()
    side.write_text("{not json")
    world.http.routes[URL] = _answer(_seg("outro", "skip", 9, 10, "o1"))
    assert api.call("sponsor_segments", {"video_id": VID})["segments"][0]["uuid"] == "o1"


def test_download_writes_sidecar_and_reports_video_id(world: World) -> None:
    music = world.tmp / "music"

    def extract(ydl: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        del ydl
        dest = music / f"{VID}.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {"title": "Vid", "requested_downloads": [{"filepath": str(dest)}]}

    world.ydl.extractor = extract
    world.http.routes[URL] = _answer(_seg("sponsor", "mute", 1, 2, "m1"))
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": VID})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"
    side = json.loads((music / f"{VID}.sponsor.json").read_text())
    assert [s["uuid"] for s in side] == ["m1"]
    item = api.call("downloads_list", {})["items"][0]
    assert (item["video_id"], item["guid"]) == (VID, None)
    # A fresh core (no memory cache) answers from the sidecar, offline.
    world.http.routes[URL] = NetworkError("offline")
    world.configure()
    assert api.call("sponsor_segments", {"video_id": VID})["segments"][0]["uuid"] == "m1"


def test_download_survives_sponsorblock_failure(world: World) -> None:
    music = world.tmp / "music"

    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        dest = music / f"{VID}.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {"title": "Vid", "requested_downloads": [{"filepath": str(dest)}]}

    world.ydl.extractor = extract
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": VID})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"
    assert not (music / f"{VID}.sponsor.json").exists()


def test_old_index_entries_get_video_id_from_the_file_name(world: World) -> None:
    music = world.tmp / "music"
    music.mkdir()
    (music / "abc.m4a").write_bytes(b"x")
    state = world.tmp / "state"
    state.mkdir()
    old = {"path": str(music / "abc.m4a"), "title": "t", "source": "youtube"}
    (state / "downloads.json").write_text(json.dumps([old]))
    world.configure()
    item = api.call("downloads_list", {})["items"][0]
    assert (item["video_id"], item["guid"]) == ("abc", None)


def test_http_get_keeps_the_status(monkeypatch: pytest.MonkeyPatch) -> None:
    resp = requests.Response()
    resp.status_code = 404

    def fake_get(*_a: Any, **_k: Any) -> requests.Response:
        return resp

    monkeypatch.setattr(http._SESSION, "get", fake_get)
    with pytest.raises(NetworkError) as info:
        http.http_get("https://x/y")
    assert info.value.status == 404

    def offline(*_a: Any, **_k: Any) -> requests.Response:
        raise requests.ConnectionError("down")

    monkeypatch.setattr(http._SESSION, "get", offline)
    with pytest.raises(NetworkError) as info:
        http.http_get("https://x/y")
    assert info.value.status is None
