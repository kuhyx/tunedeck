"""YouTube downloads record which audio track they saved (LocalTrack + audio_track event)."""

from __future__ import annotations

import json
import shutil
from pathlib import Path
from typing import Any

from tests.conftest import FIXTURES, FakeYDL, World
from tests.test_ytdlp_audiotrack import AI_ONLY, TRAP
from tunedeck_core import api

NEW_FIELDS = ("itag", "audio_track_id", "acont", "filesize", "ai_dub")


def _download(world: World, formats: list[dict[str, Any]]) -> dict[str, Any]:
    music = world.tmp / "music"

    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        dest = music / "vid.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {
            "title": "Vid",
            "formats": formats,
            "requested_downloads": [{"filepath": str(dest)}],
        }

    world.ydl.extractor = extract
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": "vid"})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"
    (item,) = api.call("downloads_list", {})["items"]
    return dict(item)


def test_download_saves_the_original_track_fields(world: World) -> None:
    item = _download(world, TRAP)
    assert {k: item[k] for k in NEW_FIELDS} == {
        "itag": 140,
        "audio_track_id": None,
        "acont": "original",
        "filesize": 1140,  # YouTube's contentLength, not the tagged file's size
        "ai_dub": False,
    }
    (rec,) = [r for r in world.latency if r["event"] == "audio_track"]
    assert (rec["video_id"], rec["path"], rec["chosen"]["acont"]) == ("vid", "download", "original")


def test_ai_dub_only_download_is_flagged(world: World) -> None:
    item = _download(world, AI_ONLY)
    assert (item["acont"], item["ai_dub"]) == ("dubbed-auto", True)
    (rec,) = [r for r in world.latency if r["event"] == "audio_track"]
    assert rec["ai_dub"] is True


def test_old_index_entries_read_with_empty_track_fields(world: World) -> None:
    world.configure()
    song = world.tmp / "music" / "old.m4a"
    song.parent.mkdir(parents=True)
    shutil.copy(FIXTURES / "silence.m4a", song)
    old = {"path": str(song), "title": "Old", "source": "youtube"}
    state = world.tmp / "state"
    state.mkdir(exist_ok=True)
    (state / "downloads.json").write_text(json.dumps([old]))
    (item,) = api.call("downloads_list", {})["items"]
    assert {k: item[k] for k in NEW_FIELDS} == dict.fromkeys(NEW_FIELDS)
    assert Path(item["path"]).stem == item["video_id"] == "old"
