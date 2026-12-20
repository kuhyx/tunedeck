"""mutagen MP4 tagging on a real m4a and ytmusicapi -> contract shape mapping."""

from __future__ import annotations

import shutil
from pathlib import Path

import pytest

from tests.conftest import FIXTURES
from tunedeck_core import shapes, tagging
from tunedeck_core.errors import Internal

JPEG = b"\xff\xd8\xff\xe0" + b"0" * 32
PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 32


@pytest.fixture
def m4a(tmp_path: Path) -> Path:
    dest = tmp_path / "song.m4a"
    shutil.copy(FIXTURES / "silence.m4a", dest)
    return dest


def test_tag_and_read_back_jpeg_cover(m4a: Path) -> None:
    tagging.tag_m4a(m4a, tagging.Tags("Title", "Artist", "Album", JPEG))
    assert tagging.read_m4a(m4a) == {
        "title": "Title",
        "artist": "Artist",
        "album": "Album",
        "duration_s": 0,
        "cover": "jpeg",
    }


def test_png_cover_and_missing_fields(m4a: Path) -> None:
    tagging.tag_m4a(m4a, tagging.Tags("Only", None, None, PNG))
    got = tagging.read_m4a(m4a)
    assert (got["title"], got["artist"], got["album"], got["cover"]) == ("Only", None, None, "png")


def test_unknown_cover_format_is_skipped(m4a: Path) -> None:
    tagging.tag_m4a(m4a, tagging.Tags("T", "A", "B", b"RIFF....WEBP"))
    assert tagging.read_m4a(m4a)["cover"] is None
    tagging.tag_m4a(m4a, tagging.Tags("T", "A", "B", None))
    assert tagging.read_m4a(m4a)["cover"] is None


def test_tagging_non_mp4_is_internal(tmp_path: Path) -> None:
    bad = tmp_path / "x.m4a"
    bad.write_bytes(b"not an mp4 at all")
    with pytest.raises(Internal, match="tag"):
        tagging.tag_m4a(bad, tagging.Tags("T", None, None, None))
    with pytest.raises(Internal, match="tag"):
        tagging.read_m4a(bad)


def test_track_from_song_result() -> None:
    item = {
        "videoId": "v1",
        "title": "Song",
        "artists": [{"name": "A", "id": "UCa"}, {"name": "B", "id": None}, {}],
        "album": {"name": "Alb"},
        "duration_seconds": 201,
        "thumbnails": [{"url": "s"}, {"url": "l"}],
        "likeStatus": "LIKE",
        "setVideoId": "S1",
    }
    assert shapes.track(item) == {
        "video_id": "v1",
        "title": "Song",
        "artists": ["A", "B"],
        "artist_ids": ["UCa", None],
        "album": "Alb",
        "duration_s": 201,
        "thumbnail": "l",
        "liked": True,
        "set_video_id": "S1",
        "channel_id": None,
        "live": None,
        "view_count": None,
        "published": None,
    }


def test_track_fallbacks_and_collections() -> None:
    assert shapes.track(
        {"videoId": "v", "duration": "3:05", "likeStatus": "INDIFFERENT", "album": "flat"}
    ) == {
        "video_id": "v",
        "title": "",
        "artists": [],
        "artist_ids": [],
        "album": None,
        "duration_s": 185,
        "thumbnail": None,
        "liked": False,
        "set_video_id": None,
        "channel_id": None,
        "live": None,
        "view_count": None,
        "published": None,
    }
    solo = shapes.track({"videoId": "v", "artist": "Solo"})
    assert (solo["artists"], solo["artist_ids"]) == (["Solo"], [None])
    assert "browse_id" not in shapes.track({"videoId": "v", "browseId": "MPRE1"})
    assert shapes.track({"videoId": "e", "duration": "1 hr 3 min"})["duration_s"] == 3780
    album = {
        "browseId": "MPRE1",
        "title": "Alb",
        "artists": [{"name": "A"}, {"name": "B"}],
        "thumbnails": [{"url": "t"}],
    }
    assert shapes.collection(album, "album") == {
        "browse_id": "MPRE1",
        "kind": "album",
        "title": "Alb",
        "subtitle": "A, B",
        "thumbnail": "t",
    }
    artist = shapes.collection({"browseId": "UC1", "artist": "Solo"}, "artist")
    assert (artist["title"], artist["subtitle"]) == ("Solo", None)
    pl = shapes.collection({"playlistId": "PL9", "title": "P", "author": "Me"}, "playlist")
    assert (pl["browse_id"], pl["subtitle"]) == ("PL9", "Me")
    pod = shapes.collection({"browseId": "MPSP1", "author": [{"name": "Host"}]}, "podcast")
    assert (pod["title"], pod["subtitle"]) == ("", "Host")
    assert shapes.collections([{"title": "no id"}, album], "album") == [
        shapes.collection(album, "album")
    ]


def test_tracks_playable_only_and_playlists_sections() -> None:
    items = [{"videoId": "a"}, {"browseId": "x"}]
    assert [t["video_id"] for t in shapes.tracks(items)] == ["a"]
    assert shapes.playlist(
        {"playlistId": "PL1", "title": "Mix", "count": "12", "thumbnails": [{"url": "t"}]}
    ) == {"id": "PL1", "title": "Mix", "count": 12, "thumbnail": "t"}
    assert shapes.playlist({"id": "PL2", "trackCount": 3}) == {
        "id": "PL2",
        "title": "",
        "count": 3,
        "thumbnail": None,
    }
    assert shapes.playlist({"id": "PL3", "count": "1,234 songs"})["count"] == 1234
    assert shapes.playlist({"id": "PL4", "count": "many"})["count"] is None
    assert shapes.section({"title": "Quick picks", "contents": items}) == {
        "title": "Quick picks",
        "items": [shapes.track({"videoId": "a"})],
        "collections": [shapes.collection({"browseId": "x"}, "playlist")],
    }
    mixed = [
        {"title": "My Supermix", "playlistId": "RDTMAK5uy"},
        {"title": "Alb", "browseId": "MPREb_1"},
        {"title": "Art", "browseId": "UC1"},
        {"title": "no id"},
        None,
    ]
    kinds = [
        (c["browse_id"], c["kind"]) for c in shapes.section({"contents": mixed})["collections"]
    ]
    assert kinds == [("RDTMAK5uy", "playlist"), ("MPREb_1", "album"), ("UC1", "artist")]
