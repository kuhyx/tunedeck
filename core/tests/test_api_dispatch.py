"""Dispatcher: configuration, capabilities, the youtube_available gate, error mapping."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest
import requests
from ytmusicapi.exceptions import YTMusicError, YTMusicServerError, YTMusicUserError

from tests.conftest import World
from tunedeck_core import api

YOUTUBE_METHODS = {
    "ytdlp_update": {},
    "auth_status": {},
    "auth_set_cookies": {"cookies": "a=b"},
    "search_music": {"query": "q", "filter": "songs"},
    "browse": {"browse_id": "MPRE1", "kind": "album"},
    "search_youtube": {"query": "q"},
    "artist": {"artist_id": "UC1"},
    "artist_section": {"artist_id": "UC1", "section": "songs"},
    "channel": {"channel_id": "UC1", "tab": "videos"},
    "home": {},
    "liked_songs": {},
    "library_playlists": {},
    "playlist": {"id": "PL"},
    "rate_song": {"video_id": "v", "rating": "like"},
    "create_playlist": {"title": "t"},
    "add_playlist_items": {"playlist_id": "p", "video_ids": ["v"]},
    "remove_playlist_items": {"playlist_id": "p", "video_ids": ["v"]},
    "add_history_item": {"video_id": "v"},
    "extract_audio": {"video_id": "v"},
    "sponsor_segments": {"video_id": "v"},
    "download_start": {"source": "youtube", "video_id": "v"},
    "audit_downloads": {},
    "radio": {"video_id": "v"},
    "video_details": {"video_id": "v"},
}
CONTRACT = {
    *YOUTUBE_METHODS,
    "capabilities",
    "ytdlp_version",
    "auth_logout",
    "download_status",
    "downloads_list",
    "downloads_shrink",
    "rss_search",
    "rss_subscribe",
    "rss_unsubscribe",
    "rss_subscriptions",
    "rss_episodes",
    "settings_get",
    "settings_set",
    "queue_get",
    "queue_set",
    "delete_local",
    "downloads_view_get",
    "downloads_view_set",
    "position_get",
    "position_set",
}


def test_method_table_is_exactly_the_contract() -> None:
    assert set(api.METHODS) == CONTRACT
    gated = {name for name, m in api.METHODS.items() if m.needs_youtube is True}
    assert gated == set(YOUTUBE_METHODS) - {"download_start"}


def test_unconfigured_call_is_internal() -> None:
    api.reset()
    assert api.call("capabilities", {}) == {
        "error": {"code": "internal", "message": "core not configured"}
    }


def test_unknown_method_and_bad_params(world: World) -> None:
    world.configure()
    assert api.call("nope", {})["error"]["code"] == "bad_params"
    assert api.call("rss_subscribe", {})["error"] == {
        "code": "bad_params",
        "message": "missing or invalid 'feed_url' (expected str)",
    }
    assert (
        api.call("search_music", {"query": "q", "filter": "videos!"})["error"]["code"]
        == "bad_params"
    )


@pytest.mark.parametrize(
    "bad",
    [
        {},
        {"state_dir": 1, "youtube_available": True},
        {"state_dir": "/x", "youtube_available": "yes"},
        {"state_dir": "/x", "youtube_available": True, "remote_components": "ejs"},
        {"state_dir": "/x", "youtube_available": True, "http_headers": {"a": 1}},
    ],
)
def test_configure_rejects_bad_config(bad: dict[str, Any], world: World) -> None:
    with pytest.raises(api.BadParams):
        api.configure(bad, deps=world.deps())


@pytest.mark.parametrize(("method", "params"), sorted(YOUTUBE_METHODS.items()))
def test_youtube_gate_blocks_without_network(
    world: World, method: str, params: dict[str, Any]
) -> None:
    world.configure(youtube_available=False)
    out = api.call(method, params)
    assert out["error"]["code"] == "youtube_unavailable"
    assert world.http.requests == []
    assert world.ytm_factory_calls == []
    assert world.load_calls == []
    assert world.ydl.calls == []


def test_capabilities_both_branches(world: World) -> None:
    world.configure(youtube_available=False)
    assert api.call("capabilities", {}) == {"youtube_available": False, "ytdlp_version": None}
    assert world.load_calls == []
    world.configure(youtube_available=True, ytdlp_path="/files/yt-dlp")
    assert api.call("capabilities", {}) == {
        "youtube_available": True,
        "ytdlp_version": "2026.10.15.1",
    }
    assert world.load_calls == ["/files/yt-dlp"]
    assert api.call("ytdlp_version", {}) == {"version": "2026.10.15.1"}
    assert world.load_calls == ["/files/yt-dlp"]


def test_ytdlp_version_null_when_unloadable(world: World) -> None:
    world.configure()

    def broken(_path: str | None) -> Any:
        raise api.ExtractFailed("yt-dlp is not installed")

    api.configure(
        {"state_dir": str(world.tmp), "youtube_available": True},
        deps=world.deps().replace(load_ytdlp=broken),
    )
    assert api.call("ytdlp_version", {}) == {"version": None}
    assert api.call("capabilities", {})["ytdlp_version"] is None


def test_rss_works_when_youtube_unavailable(world: World) -> None:
    world.configure(youtube_available=False)
    world.http.routes["https://f/x"] = (
        b'<rss version="2.0"><channel><title>Pod</title>'
        b"<item><guid>g1</guid><title>Ep</title>"
        b'<enclosure url="https://cdn/1.mp3" type="audio/mpeg"/></item></channel></rss>'
    )
    world.http.routes["https://cdn/1.mp3"] = b"ID3audio"
    assert api.call("rss_subscribe", {"feed_url": "https://f/x"})["feed"]["title"] == "Pod"
    eps = api.call("rss_episodes", {"feed_url": "https://f/x"})["items"]
    job = api.call("download_start", {"source": "rss", "episode": eps[0]})
    assert job["state"] == "queued"
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert done["state"] == "done"
    local = api.call("downloads_list", {})["items"]
    assert [(t["title"], t["artist"], t["source"]) for t in local] == [("Ep", "Pod", "rss")]
    assert Path(local[0]["path"]).read_bytes() == b"ID3audio"


@pytest.mark.parametrize(
    ("exc", "code"),
    [
        (YTMusicUserError("bad"), "bad_params"),
        (YTMusicServerError("Server returned HTTP 503: Unavailable.\n"), "network"),
        (YTMusicServerError("Server returned HTTP 401: Unauthorized.\n"), "not_logged_in"),
        (YTMusicError("odd"), "extract_failed"),
        (requests.ConnectionError("down"), "network"),
        (ValueError("boom"), "internal"),
    ],
)
def test_exception_mapping(world: World, exc: Exception, code: str) -> None:
    world.ytm.answers["get_home"] = exc
    world.configure()
    out = api.call("home", {})
    assert out["error"]["code"] == code
    json.dumps(out)


def test_call_json_wraps_and_survives_bad_json(world: World) -> None:
    world.configure(youtube_available=False)
    assert json.loads(api.call_json("capabilities", "{}"))["youtube_available"] is False
    assert json.loads(api.call_json("capabilities", ""))["youtube_available"] is False
    assert json.loads(api.call_json("capabilities", "[1]"))["error"]["code"] == "bad_params"
    assert json.loads(api.call_json("capabilities", "{nope"))["error"]["code"] == "bad_params"
    assert (
        json.loads(
            api.configure_json(
                json.dumps({"state_dir": str(world.tmp), "youtube_available": False})
            )
        )["ok"]
        is True
    )
    assert json.loads(api.configure_json("{}"))["error"]["code"] == "bad_params"
