"""Rule 8 for files: downloads are tagged/indexed with the original title; retag fixes old ones."""

from __future__ import annotations

import json
import shutil
from pathlib import Path
from typing import Any

import pytest

from tests.conftest import FIXTURES, FakeYDL, World
from tunedeck_core import api, oembed, original_title, tagging
from tunedeck_core.core import Core
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL

ORIGINAL = json.dumps({"title": "Ein Lied - Offizielles Video", "author_name": "Kanal"}).encode()


def _download(world: World, **meta: Any) -> dict[str, Any]:
    music = world.tmp / "music"

    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        dest = music / "vid.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {
            "title": "A Song - Official Video",
            **meta,
            "requested_downloads": [{"filepath": str(dest)}],
        }

    world.ydl.extractor = extract
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": "vid"})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"
    (item,) = api.call("downloads_list", {})["items"]
    return dict(item)


def test_download_writes_the_original_title_and_channel(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    item = _download(world, uploader="Channel (translated)")
    assert (item["title"], item["artist"]) == ("Ein Lied - Offizielles Video", "Kanal")
    tags = tagging.read_m4a(Path(item["path"]))
    assert (tags["title"], tags["artist"]) == ("Ein Lied - Offizielles Video", "Kanal")


def test_music_metadata_still_wins_over_the_video_title(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    item = _download(world, track="Ein Lied", artist="Sängerin")
    assert (item["title"], item["artist"]) == ("Ein Lied", "Sängerin")


def test_download_keeps_the_ytdlp_title_when_oembed_fails(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = NetworkError("HTTP 401")
    item = _download(world, channel="Chan")
    assert (item["title"], item["artist"]) == ("A Song - Official Video", "Chan")
    (event,) = [r for r in world.latency if r["event"] == "title_original"]
    assert (event["video_id"], event["ok"]) == ("vid", False)


def _old_download(world: World, title: str, **extra: Any) -> tuple[Core, dict[str, Any]]:
    world.configure()
    song = world.tmp / "music" / "vid.m4a"
    song.parent.mkdir(parents=True)
    shutil.copy(FIXTURES / "silence.m4a", song)
    tagging.tag_m4a(song, tagging.Tags(title, "Art", "Alb", b"\xff\xd8\xffjpeg"))
    entry = {"path": str(song), "title": title, "source": "youtube", "video_id": "vid", **extra}
    other = {"path": "/gone.m4a", "title": "Gone", "source": "rss"}
    state = world.tmp / "state"
    state.mkdir(exist_ok=True)
    (state / "downloads.json").write_text(json.dumps([entry, other]))
    (item,) = api.call("downloads_list", {})["items"]
    assert api._core is not None
    return api._core, dict(item)


def test_retag_rewrites_only_the_title_in_file_and_index(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    core, item = _old_download(world, "A Song - Official Video")
    updated = original_title.retag(core, item)
    assert updated == {**item, "title": "Ein Lied - Offizielles Video"}
    tags = tagging.read_m4a(Path(item["path"]))
    assert (tags["title"], tags["artist"], tags["album"], tags["cover"]) == (
        "Ein Lied - Offizielles Video",
        "Art",
        "Alb",
        "jpeg",
    )
    index = json.loads((world.tmp / "state" / "downloads.json").read_text())
    assert [e["title"] for e in index] == ["Ein Lied - Offizielles Video", "Gone"]


@pytest.mark.parametrize("title", ["Ein Lied", "ein lied - offizielles video"])
def test_retag_leaves_a_title_that_is_part_of_the_original(world: World, title: str) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    core, item = _old_download(world, title)
    assert original_title.retag(core, item) is None
    assert tagging.read_m4a(Path(item["path"]))["title"] == title


def test_retag_on_oembed_failure_touches_nothing(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = NetworkError("offline")
    core, item = _old_download(world, "Translated")
    assert original_title.retag(core, item) is None
    assert tagging.read_m4a(Path(item["path"]))["title"] == "Translated"


@pytest.mark.parametrize("change", [{"source": "local"}, {"video_id": None}])
def test_retag_skips_non_youtube_tracks(world: World, change: dict[str, Any]) -> None:
    core, item = _old_download(world, "Translated")
    assert original_title.retag(core, item | change) is None
    assert [u for u, _ in world.http.requests if u == oembed.OEMBED_URL] == []


def test_retag_fills_an_empty_title(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    core, item = _old_download(world, "")
    updated = original_title.retag(core, item | {"title": ""})
    assert updated is not None
    assert tagging.read_m4a(Path(item["path"]))["title"] == "Ein Lied - Offizielles Video"


def _nohl_only(body: dict[str, Any], _headers: dict[str, str]) -> dict[str, Any]:
    """/player: only the no-hl title request answers (downloads extract via yt-dlp)."""
    if "hl" in body["context"]["client"]:
        raise NetworkError("offline")
    return {
        "playabilityStatus": {"status": "OK"},
        "videoDetails": {"title": "Eigener Titel", "author": "Kanal"},
    }


def test_embedding_disabled_download_and_retag_get_the_no_hl_player_title(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = NetworkError("HTTP 401")
    world.http.post_routes[PLAYER_URL] = _nohl_only
    item = _download(world, uploader="Channel (translated)")
    assert (item["title"], item["artist"]) == ("Eigener Titel", "Kanal")
    assert tagging.read_m4a(Path(item["path"]))["title"] == "Eigener Titel"
    api.reset()
    shutil.rmtree(world.tmp / "music")
    shutil.rmtree(world.tmp / "state")
    core, old = _old_download(world, "Translated")
    assert original_title.retag(core, old) == {**old, "title": "Eigener Titel"}
    assert tagging.read_m4a(Path(old["path"]))["title"] == "Eigener Titel"
