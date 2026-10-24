"""downloads_list also reports audio files the core did not download (source "local")."""

from __future__ import annotations

import shutil
import wave
from pathlib import Path

from tests.conftest import FIXTURES, World
from tunedeck_core import api, tagging


def _wav(path: Path, seconds: int) -> None:
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(1)
        out.setframerate(8000)
        out.writeframes(b"\x80" * 8000 * seconds)


def test_downloads_list_includes_foreign_audio(world: World) -> None:
    world.http.routes["https://cdn/1.mp3"] = b"ID3 not really"
    world.configure(youtube_available=False)
    music = world.tmp / "music"
    (music / "sub").mkdir(parents=True)
    tagged = music / "sub" / "tagged.m4a"
    shutil.copy(FIXTURES / "silence.m4a", tagged)
    tagging.tag_m4a(tagged, tagging.Tags("Real Title", "Real Artist", "Real Album", None))
    _wav(music / "voice memo.wav", 2)
    (music / "broken.flac").write_bytes(b"not flac")
    (music / "notes.txt").write_text("skip me")
    (music / "half.mp3.part").write_bytes(b"skip me too")
    episode = {
        "guid": "g",
        "feed_url": "https://f",
        "title": "Ep",
        "audio_url": "https://cdn/1.mp3",
    }
    job = api.call("download_start", {"source": "rss", "episode": episode})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"

    items = api.call("downloads_list", {})["items"]
    assert [(i["title"], i["source"]) for i in items] == [
        ("Ep", "rss"),
        ("broken", "local"),
        ("Real Title", "local"),
        ("voice memo", "local"),
    ]
    by_title = {i["title"]: i for i in items}
    assert by_title["Real Title"] == {
        "path": str(tagged),
        "title": "Real Title",
        "artist": "Real Artist",
        "album": "Real Album",
        "duration_s": 0,
        "source": "local",
        "video_id": None,
        "guid": None,
        **dict.fromkeys(("itag", "audio_track_id", "acont", "filesize", "ai_dub")),
        "added_at": int(tagged.stat().st_mtime),
        "size_bytes": tagged.stat().st_size,
    }
    assert by_title["voice memo"]["duration_s"] == 2
    assert by_title["voice memo"]["artist"] is None
    assert by_title["broken"]["duration_s"] is None
    assert (by_title["Ep"]["guid"], by_title["Ep"]["video_id"]) == ("g", None)


def test_downloads_list_without_downloads_dir(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("downloads_list", {}) == {"items": []}
