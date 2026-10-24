"""yt-dlp runtime: flat search entries mapped to Track."""

from __future__ import annotations

from tests.conftest import COOKIE, YdlState, make_fake_module
from tunedeck_core import ytdlp_runtime as rt
from tunedeck_core.ytflat import flat_tracks


def _runtime(state: YdlState, cookie: str | None = COOKIE) -> rt.YtdlpRuntime:
    return rt.YtdlpRuntime(make_fake_module(state), rt.YtdlpConfig(), cookie)


def test_search_youtube_flat_entries() -> None:
    entries = [
        {
            "id": "a1",
            "title": "One",
            "duration": 200,
            "channel": "Chan",
            "channel_id": "UCchan",
            "live_status": "is_live",
            "view_count": 1500,
            "timestamp": 1.7e9,
            "thumbnails": [{"url": "s"}, {"url": "big"}],
        },
        {"id": "b2", "title": "Two", "uploader": "Up", "live_status": "was_live"},
        {"title": "no id"},
    ]
    state = YdlState(extractor=lambda _y, _u, _d: {"entries": entries})
    items = flat_tracks(_runtime(state).flat("ytsearch5:lofi")["entries"])
    assert state.calls == [("ytsearch5:lofi", False)]
    assert state.instances[0].params["extract_flat"] == "in_playlist"
    assert items == [
        {
            "video_id": "a1",
            "title": "One",
            "artists": ["Chan"],
            "artist_ids": [None],
            "album": None,
            "duration_s": 200,
            "thumbnail": "big",
            "liked": None,
            "set_video_id": None,
            "channel_id": "UCchan",
            "live": True,
            "view_count": 1500,
            "published": 1700000000,
        },
        {
            "video_id": "b2",
            "title": "Two",
            "artists": ["Up"],
            "artist_ids": [None],
            "album": None,
            "duration_s": None,
            "thumbnail": None,
            "liked": None,
            "set_video_id": None,
            "channel_id": None,
            "live": False,
            "view_count": None,
            "published": None,
        },
    ]
    empty = YdlState(extractor=lambda _y, _u, _d: {})
    assert flat_tracks(_runtime(empty).flat("ytsearch1:x").get("entries") or []) == []
