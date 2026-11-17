"""search_youtube sort / filters / paging, row metadata, and video_details.

Flat video entries copy the keys yt-dlp master 2026.10.10.211620 builds in
extractor/youtube/_tab.py (`_extract_video` and `_extract_lockup_view_model`
both set `view_count`, `channel`, `duration`, and `timestamp` only with the
`youtubetab:approximate_date` extractor arg). Source-derived, not a live dump:
www.youtube.com is blocked on the dev PC. The YouTube Music rows are a real
ytmusicapi 1.12.3 dump (tests/fixtures/ytm_search_lofi.json).
"""

from __future__ import annotations

import base64
import json
from pathlib import Path
from typing import Any
from urllib.parse import quote

import pytest

from tests.conftest import FakeYDL, FakeYtdlpError, World
from tunedeck_core import api, search_sp, shapes

FIXTURES = Path(__file__).parent / "fixtures"
RESULTS = "https://www.youtube.com/results?search_query=lofi&sp="


def _sp(raw: bytes) -> str:
    return base64.b64encode(raw).decode()


def _video(video_id: str, **extra: Any) -> dict[str, Any]:
    return {
        "_type": "url",
        "ie_key": "Youtube",
        "id": video_id,
        "url": f"https://www.youtube.com/watch?v={video_id}",
        "title": f"T{video_id}",
        "duration": 61,
        "channel_id": "UCchan",
        "channel": "Chan",
        "uploader": "Chan",
        "view_count": 1234,
        "timestamp": 1700000000,
        "live_status": None,
        **extra,
    }


def test_sp_default_equals_ytdlp_search_params() -> None:
    # yt-dlp's own YoutubeSearchIE._SEARCH_PARAMS: type=video, field 30 = 1.
    assert search_sp.encode() == "EgIQAfABAQ=="


@pytest.mark.parametrize(
    ("kwargs", "raw"),
    [
        ({"sort": "view_count"}, b"\x08\x03\x12\x02\x10\x01\xf0\x01\x01"),
        ({"sort": "upload_date"}, b"\x08\x02\x12\x02\x10\x01\xf0\x01\x01"),
        # yt-dlp's test URL sp=EgQIBBgB: filters {1: 4 (month), 3: 1 (short)}.
        (
            {"uploaded": "month", "duration": "short"},
            b"\x12\x06\x08\x04\x10\x01\x18\x01\xf0\x01\x01",
        ),
        ({"uploaded": "hour"}, b"\x12\x04\x08\x01\x10\x01\xf0\x01\x01"),
        ({"duration": "long"}, b"\x12\x04\x10\x01\x18\x02\xf0\x01\x01"),
        ({"duration": "medium"}, b"\x12\x04\x10\x01\x18\x03\xf0\x01\x01"),
    ],
)
def test_sp_encodes_sort_and_filters(kwargs: dict[str, str], raw: bytes) -> None:
    assert search_sp.encode(**kwargs) == _sp(raw)


def _route(world: World, answers: dict[str, dict[str, Any] | Exception]) -> None:
    def extract(_y: FakeYDL, url: str, _d: bool) -> dict[str, Any]:
        answer = answers[url]
        if isinstance(answer, Exception):
            raise answer
        return answer

    world.ydl.extractor = extract


def test_search_videos_rows_carry_views_age_and_page(world: World) -> None:
    url = RESULTS + quote(search_sp.encode(), safe="")
    full = [_video(f"v{i}") for i in range(20)]
    _route(world, {url: {"entries": full}})
    world.configure()
    out = api.call("search_youtube", {"query": "lofi"})
    first = out["items"][0]
    assert (first["view_count"], first["published"], first["artists"]) == (
        1234,
        1700000000,
        ["Chan"],
    )
    assert out["next_page"] == 1
    params = world.ydl.instances[-1].params
    assert params["playlist_items"] == "1-20"
    # skip=authcheck: with cookies set, a tab whose webpage download failed
    # raised "Playlists that require authentication may not extract
    # correctly ..." (2026-11-11) instead of trying the API.
    assert params["extractor_args"] == {
        "youtubetab": {"approximate_date": [""], "skip": ["authcheck"]}
    }


def test_search_sort_filters_and_second_page(world: World) -> None:
    sp = search_sp.encode(sort="view_count", duration="long", uploaded="week")
    url = RESULTS + quote(sp, safe="")
    _route(world, {url: {"entries": [_video("a", view_count=None, timestamp=None)]}})
    world.configure()
    out = api.call(
        "search_youtube",
        {"query": "lofi", "sort": "view_count", "duration": "long", "uploaded": "week", "page": 1},
    )
    assert out["next_page"] is None
    assert (out["items"][0]["view_count"], out["items"][0]["published"]) == (None, None)
    assert world.ydl.instances[-1].params["playlist_items"] == "21-40"


def test_search_channels_page_and_bad_params(world: World) -> None:
    world.configure()
    for params in (
        {"query": "q", "sort": "rating"},
        {"query": "q", "duration": "huge"},
        {"query": "q", "uploaded": "decade"},
        {"query": "q", "filter": "channels", "sort": "view_count"},
        {"query": "q", "filter": "playlists", "duration": "short"},
        {"query": "q", "page": -1},
    ):
        assert api.call("search_youtube", params)["error"]["code"] == "bad_params"
    assert world.ydl.calls == []


def test_video_details_full_extraction_cached(world: World) -> None:
    watch = "https://www.youtube.com/watch?v="
    info = {
        "id": "a",
        "upload_date": "20080529",
        "timestamp": 1212060266,
        "view_count": 99,
        "like_count": 7,
        "comment_count": 5,
    }
    _route(world, {watch + "a": info, watch + "bad": FakeYtdlpError("Video unavailable")})
    world.configure()
    out = api.call("video_details", {"video_id": "a"})
    assert out == {
        "video_id": "a",
        "upload_date": "2008-05-29",
        "timestamp": 1212060266,
        "view_count": 99,
        "like_count": 7,
        "comment_count": 5,
    }
    params = world.ydl.instances[-1].params
    assert params["ignore_no_formats_error"] is True
    assert "extract_flat" not in params
    assert api.call("video_details", {"video_id": "a"}) == out
    assert world.ydl.calls == [(watch + "a", False)]
    assert api.call("video_details", {"video_id": "bad"})["error"]["code"] == "extract_failed"
    assert api.call("video_details", {})["error"]["code"] == "bad_params"


def test_video_details_missing_fields_stay_null(world: World) -> None:
    watch = "https://www.youtube.com/watch?v="
    _route(world, {watch + "b": {"id": "b", "upload_date": "garbage"}})
    world.configure()
    out = api.call("video_details", {"video_id": "b"})
    assert out == {
        "video_id": "b",
        "upload_date": None,
        "timestamp": None,
        "view_count": None,
        "like_count": None,
        "comment_count": None,
    }


def test_ytmusic_rows_carry_parsed_views() -> None:
    dump = json.loads((FIXTURES / "ytm_search_lofi.json").read_text())
    songs = shapes.tracks(dump["songs"])
    videos = shapes.tracks(dump["videos"])
    assert [t["view_count"] for t in songs] == [81_000, 83]
    assert [t["view_count"] for t in videos] == [16_000_000, 4_100_000]
    assert all(t["published"] is None for t in [*songs, *videos])


@pytest.mark.parametrize(
    ("raw", "count"),
    [
        ("1.2B", 1_200_000_000),
        ("999", 999),
        ("12,345", 12_345),
        ("", None),
        (None, None),
        ("K", None),
    ],
)
def test_short_count(raw: str | None, count: int | None) -> None:
    assert shapes.short_count(raw) == count
