"""channel, search_youtube filters and browse yt_playlist through faked yt-dlp.

Flat entries copy the dicts yt-dlp 2026.06.09 builds in extractor/youtube/_tab.py
(`_extract_video`, `_extract_channel_renderer`, `_extract_lockup_view_model`,
the `playlistRenderer` branch of `_grid_entries`).
"""

from __future__ import annotations

from typing import Any

import pytest

from tests.conftest import FakeYDL, FakeYtdlpError, World
from tunedeck_core import api

CHANNEL_URL = "https://www.youtube.com/channel/UCchan/"


def _video(video_id: str, live_status: str | None = None) -> dict[str, Any]:
    return {
        "_type": "url",
        "ie_key": "Youtube",
        "id": video_id,
        "url": f"https://www.youtube.com/watch?v={video_id}",
        "title": f"T{video_id}",
        "duration": 60,
        "channel_id": "UCchan",
        "channel": "Chan",
        "uploader": "Chan",
        "thumbnails": [{"url": f"https://i.ytimg.com/vi/{video_id}/hq.jpg"}],
        "live_status": live_status,
    }


LOCKUP_PLAYLIST = {
    "_type": "url",
    "ie_key": "YoutubeTab",
    "id": "PLlock",
    "url": "https://www.youtube.com/playlist?list=PLlock",
    "title": "Lockup",
    "thumbnails": [{"url": "https://i.ytimg.com/pl.jpg"}],
}
RENDERER_PLAYLIST = {
    "_type": "url",
    "ie_key": "YoutubeTab",
    "id": "PLold",
    "url": "https://www.youtube.com/playlist?list=PLold",
    "title": "Old",
}
CHANNEL_HIT = {
    "_type": "url",
    "url": "https://www.youtube.com/channel/UCsX",
    "id": "UCsX",
    "ie_key": "YoutubeTab",
    "channel": "Kurzgesagt",
    "uploader": "Kurzgesagt",
    "channel_id": "UCsX",
    "title": "Kurzgesagt",
    "uploader_id": "@kurzgesagt",
    "channel_follower_count": 24000000,
    "thumbnails": [{"url": "//yt3.ggpht.com/small"}, {"url": "//yt3.ggpht.com/big"}],
}


def _route(world: World, answers: dict[str, dict[str, Any] | Exception]) -> None:
    def extract(_y: FakeYDL, url: str, _d: bool) -> dict[str, Any]:
        answer = answers[url]
        if isinstance(answer, Exception):
            raise answer
        return answer

    world.ydl.extractor = extract


def test_channel_videos_pages_of_fifty(world: World) -> None:
    full = [_video(f"v{i}") for i in range(50)]
    info = {"channel": "Chan", "title": "Chan - Videos", "entries": full}
    _route(world, {CHANNEL_URL + "videos": info})
    world.configure()
    first = api.call("channel", {"channel_id": "UCchan", "tab": "videos"})
    assert (first["title"], len(first["items"]), first["next_page"]) == ("Chan", 50, 1)
    assert (first["items"][0]["channel_id"], first["collections"]) == ("UCchan", [])
    params = world.ydl.instances[-1].params
    assert (params["extract_flat"], params["playlist_items"]) == ("in_playlist", "1-50")
    info["entries"] = full[:3]
    second = api.call("channel", {"channel_id": "UCchan", "tab": "videos", "page": 1})
    assert (len(second["items"]), second["next_page"]) == (3, None)
    assert world.ydl.instances[-1].params["playlist_items"] == "51-100"


def test_channel_live_tab_puts_live_now_first(world: World) -> None:
    entries = [_video("old", "was_live"), _video("now", "is_live"), _video("soon", "is_upcoming")]
    _route(world, {CHANNEL_URL + "streams": {"uploader": "Up", "title": "x", "entries": entries}})
    world.configure()
    out = api.call("channel", {"channel_id": "UCchan", "tab": "live"})
    assert out["title"] == "Up"
    assert [(t["video_id"], t["live"]) for t in out["items"]] == [
        ("now", True),
        ("old", False),
        ("soon", False),
    ]


def test_channel_playlists_tab(world: World) -> None:
    info = {"title": "Chan - Playlists", "entries": [LOCKUP_PLAYLIST, RENDERER_PLAYLIST]}
    _route(world, {CHANNEL_URL + "playlists": info})
    world.configure()
    out = api.call("channel", {"channel_id": "UCchan", "tab": "playlists"})
    assert out["title"] == "Chan - Playlists"
    assert out["items"] == []
    assert out["collections"] == [
        {
            "browse_id": "PLlock",
            "kind": "yt_playlist",
            "title": "Lockup",
            "subtitle": None,
            "thumbnail": "https://i.ytimg.com/pl.jpg",
        },
        {
            "browse_id": "PLold",
            "kind": "yt_playlist",
            "title": "Old",
            "subtitle": None,
            "thumbnail": None,
        },
    ]


@pytest.mark.parametrize(
    ("message", "code"),
    [
        (
            "ERROR: [youtube:tab] UCchan: The channel/playlist does not exist and the URL",
            "not_found",
        ),
        ("ERROR: [youtube:tab] UCchan: HTTP Error 404: Not Found", "not_found"),
        ("ERROR: [youtube:tab] UCchan: Unable to download API page", "extract_failed"),
    ],
)
def test_channel_failures(world: World, message: str, code: str) -> None:
    _route(world, {CHANNEL_URL + "videos": FakeYtdlpError(message)})
    world.configure()
    out = api.call("channel", {"channel_id": "UCchan", "tab": "videos"})
    assert out["error"]["code"] == code


def test_channel_without_the_tab_is_empty(world: World) -> None:
    err = FakeYtdlpError("ERROR: [youtube:tab] UCchan: This channel does not have a streams tab")
    _route(world, {CHANNEL_URL + "streams": err})
    world.configure()
    out = api.call("channel", {"channel_id": "UCchan", "tab": "live"})
    assert out == {"title": "", "items": [], "collections": [], "next_page": None}


def test_channel_bad_params(world: World) -> None:
    world.configure()
    for params in (
        {"channel_id": "UCchan", "tab": "shorts"},
        {"channel_id": "UCchan", "tab": "videos", "page": -1},
        {"tab": "videos"},
    ):
        assert api.call("channel", params)["error"]["code"] == "bad_params"
    assert world.ydl.calls == []


def test_search_youtube_filters(world: World) -> None:
    channels = "https://www.youtube.com/results?search_query=lo+fi+%26+chill&sp=EgIQAg%3D%3D"
    playlists = "https://www.youtube.com/results?search_query=lo+fi+%26+chill&sp=EgIQAw%3D%3D"
    # The default videos sp is yt-dlp's own `ytsearch` one (type=video + field 30).
    videos_url = "https://www.youtube.com/results?search_query=lo+fi+%26+chill&sp=EgIQAfABAQ%3D%3D"
    _route(
        world,
        {
            videos_url: {"entries": [_video("z")]},
            channels: {"entries": [CHANNEL_HIT, _video("stray")]},
            playlists: {"entries": [LOCKUP_PLAYLIST, CHANNEL_HIT, RENDERER_PLAYLIST]},
        },
    )
    world.configure()
    videos = api.call("search_youtube", {"query": "lo fi & chill"})
    assert ([t["video_id"] for t in videos["items"]], videos["collections"]) == (["z"], [])
    found = api.call("search_youtube", {"query": "lo fi & chill", "filter": "channels"})
    assert found == {
        "items": [],
        "collections": [
            {
                "browse_id": "UCsX",
                "kind": "channel",
                "title": "Kurzgesagt",
                "subtitle": "@kurzgesagt",
                "thumbnail": "https://yt3.ggpht.com/big",
            }
        ],
        "next_page": None,
    }
    params = world.ydl.instances[-1].params
    assert (params["extract_flat"], params["playlist_items"]) == ("in_playlist", "1-20")
    lists = api.call("search_youtube", {"query": "lo fi & chill", "filter": "playlists"})
    assert [(c["browse_id"], c["kind"]) for c in lists["collections"]] == [
        ("PLlock", "yt_playlist"),
        ("PLold", "yt_playlist"),
    ]
    assert world.ydl.calls[-1] == (playlists, False)
    bad = api.call("search_youtube", {"query": "q", "filter": "shorts"})
    assert bad["error"]["code"] == "bad_params"


def test_browse_youtube_playlist(world: World) -> None:
    url = "https://www.youtube.com/playlist?list=PLx"
    _route(world, {url: {"title": "Mix", "entries": [_video("a"), {"title": "deleted"}]}})
    world.configure()
    out = api.call("browse", {"browse_id": "PLx", "kind": "yt_playlist"})
    assert (out["title"], [t["video_id"] for t in out["items"]]) == ("Mix", ["a"])
    params = world.ydl.instances[-1].params
    assert params["extract_flat"] == "in_playlist"
    assert "playlist_items" not in params
    assert world.ytm_factory_calls == []
