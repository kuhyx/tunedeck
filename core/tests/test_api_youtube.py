"""YouTube / YouTube Music methods through api.call with faked clients."""

from __future__ import annotations

import os
import shutil
import stat
from pathlib import Path
from typing import Any
from unittest import mock

import pytest
import requests
from ytmusicapi import YTMusic
from ytmusicapi.exceptions import YTMusicServerError
from ytmusicapi.models.content.enums import LikeStatus

from tests.conftest import COOKIE, FIXTURES, FakeYDL, World
from tunedeck_core import api, tagging

ACCOUNT = {"accountName": "Kuhy", "channelHandle": "@k", "accountPhotoUrl": "p"}
SONG = {"videoId": "v1", "title": "S", "artists": [{"name": "A"}], "setVideoId": "sv1"}


def test_auth_status_set_cookies_logout(world: World) -> None:
    world.ytm.answers["get_account_info"] = ACCOUNT
    cookie_file = world.tmp / "state" / "cookies.txt"
    world.configure(cookies=None, cookies_path=str(cookie_file))
    assert api.call("auth_status", {}) == {"logged_in": False, "account_name": None}
    assert api.call("liked_songs", {})["error"]["code"] == "not_logged_in"
    out = api.call("auth_set_cookies", {"cookies": COOKIE})
    assert out == {"logged_in": True, "account_name": "Kuhy"}
    assert cookie_file.read_text() == COOKIE
    assert stat.S_IMODE(os.stat(cookie_file).st_mode) == 0o600
    world.configure(cookies=None, cookies_path=str(cookie_file))
    assert api.call("auth_status", {})["logged_in"] is True
    assert api.call("auth_logout", {}) == {}
    assert not cookie_file.exists()
    assert api.call("auth_logout", {}) == {}
    assert api.call("auth_status", {})["logged_in"] is False


def test_auth_status_incomplete_cookie_and_expired(world: World) -> None:
    world.configure(cookies="SID=only")
    world.deps()  # factory is the fake; real header derivation is unit-tested
    world.ytm.answers["get_account_info"] = api.NotLoggedIn("missing __Secure-3PAPISID")
    assert api.call("auth_status", {}) == {"logged_in": False, "account_name": None}
    world.ytm.answers["get_account_info"] = YTMusicServerError("401 Unauthorized")
    assert api.call("auth_status", {}) == {"logged_in": False, "account_name": None}


def _account_error(renderer: dict[str, object]) -> KeyError:
    """What the real get_account_info raises for this account menu."""
    menu = {"actions": [{"openPopupAction": {"popup": {"multiPageMenuRenderer": renderer}}}]}
    client = YTMusic()
    with (
        mock.patch.object(client, "_check_auth"),
        mock.patch.object(client, "_send_request", return_value=menu),
        pytest.raises(KeyError) as caught,
    ):
        client.get_account_info()
    return caught.value


def test_auth_status_signed_out_menu_is_logged_out(world: World) -> None:
    # Dead cookies: HTTP 200 with a menu that has no account header.
    world.ytm.answers["get_account_info"] = _account_error({"sections": []})
    world.configure()
    logged_out = {"logged_in": False, "account_name": None}
    assert api.call("auth_status", {}) == logged_out
    assert api.call("auth_set_cookies", {"cookies": COOKIE}) == logged_out


def test_auth_status_changed_account_header_is_still_an_error(world: World) -> None:
    world.ytm.answers["get_account_info"] = _account_error({"header": {"newRenderer": {}}})
    world.configure()
    assert api.call("auth_status", {})["error"]["code"] == "internal"


@pytest.mark.parametrize(
    ("button", "code"),
    [({"signInEndpoint": {"hack": True}}, "not_logged_in"), ({"other": {}}, "internal")],
)
def test_liked_songs_sign_in_page(world: World, button: dict[str, object], code: str) -> None:
    # Dead cookies: HTTP 200 with a one-column "Sign in" page.
    page = {"contents": {"singleColumnBrowseResultsRenderer": {"navigationEndpoint": button}}}
    client = YTMusic()
    with (
        mock.patch.object(client, "_check_auth"),
        mock.patch.object(client, "_send_request", return_value=page),
        pytest.raises(KeyError) as caught,
    ):
        client.get_liked_songs()
    world.ytm.answers["get_liked_songs"] = caught.value
    world.configure()
    world.ytm.answers["get_playlist"] = caught.value
    assert api.call("liked_songs", {})["error"]["code"] == code
    assert api.call("playlist", {"id": "LM"})["error"]["code"] == code


def test_client_is_cached_until_cookie_changes(world: World) -> None:
    world.ytm.answers["get_home"] = [{"title": "Mix", "contents": [SONG]}]
    world.configure()
    api.call("home", {})
    api.call("home", {})
    assert world.ytm_factory_calls == [COOKIE]
    world.ytm.answers["get_account_info"] = ACCOUNT
    api.call("auth_set_cookies", {"cookies": "__Secure-3PAPISID=new"})
    api.call("home", {})
    assert world.ytm_factory_calls == [COOKIE, "__Secure-3PAPISID=new"]


def test_library_reads(world: World) -> None:
    a = world.ytm.answers
    a["search"] = [SONG, {"browseId": "MPRE", "title": "Alb"}]
    a["get_home"] = [
        {"title": "Mix", "contents": [SONG, {"browseId": "x"}, {"playlistId": "MPSP"}]}
    ]
    a["get_liked_songs"] = {"tracks": [SONG]}  # real API omits likeStatus here
    a["get_library_playlists"] = [{"playlistId": "PL", "title": "P", "count": "2"}]
    a["get_playlist"] = {"id": "PL", "title": "P", "trackCount": 1, "tracks": [SONG]}
    world.configure()
    found = api.call("search_music", {"query": "q", "filter": "albums"})
    assert found["items"] == []
    assert [c["browse_id"] for c in found["collections"]] == ["MPRE"]
    assert world.ytm.calls[0] == ("search", ("q",), {"filter": "albums", "limit": 20})
    songs = api.call("search_music", {"query": "q", "filter": "songs"})
    assert ([t["video_id"] for t in songs["items"]], songs["collections"]) == (["v1"], [])
    home = api.call("home", {})["sections"][0]
    assert home["items"][0]["video_id"] == "v1"
    assert [(c["browse_id"], c["kind"]) for c in home["collections"]] == [
        ("x", "playlist"),
        ("MPSP", "podcast"),
    ]
    assert api.call("liked_songs", {"limit": 5})["items"][0]["liked"] is True
    assert world.ytm.calls[-1] == ("get_liked_songs", (), {"limit": 5})
    assert api.call("library_playlists", {})["items"][0]["count"] == 2
    pl = api.call("playlist", {"id": "PL"})
    assert pl["playlist"] == {"id": "PL", "title": "P", "count": 1, "thumbnail": None}
    assert pl["items"][0]["set_video_id"] == "sv1"
    assert api.call("liked_songs", {"limit": 0})["error"]["code"] == "bad_params"


def test_playlist_is_bounded(world: World) -> None:
    # "Liked Music" (LM) holds thousands: never fetch a playlist unbounded.
    world.ytm.answers["get_playlist"] = {"id": "LM", "title": "Liked Music", "tracks": [SONG]}
    world.configure()
    assert api.call("playlist", {"id": "LM"})["items"][0]["video_id"] == "v1"
    assert world.ytm.calls[-1] == ("get_playlist", ("LM",), {"limit": 200})
    api.call("playlist", {"id": "LM", "limit": 5})
    assert world.ytm.calls[-1] == ("get_playlist", ("LM",), {"limit": 5})
    assert api.call("playlist", {"id": "LM", "limit": 0})["error"]["code"] == "bad_params"


def test_playlist_without_id_never_reaches_the_app_as_null(world: World) -> None:
    # An id-less header crashed the app's Playlist.fromJson (null check, a1c79313).
    a = world.ytm.answers
    a["get_library_playlists"] = [{"title": "No id"}, {"playlistId": "PL", "title": "P"}]
    a["get_playlist"] = {"title": "Headerless", "tracks": [SONG]}
    world.configure()
    assert [x["id"] for x in api.call("library_playlists", {})["items"]] == ["PL"]
    assert api.call("playlist", {"id": "PLX"})["playlist"]["id"] == "PLX"


TRACKED_SONG = {"playbackTracking": {"videostatsPlaybackUrl": {"baseUrl": "https://s.example/p"}}}


def test_library_writes(world: World) -> None:
    a = world.ytm.answers
    a["rate_song"] = None
    a["create_playlist"] = "PLnew"
    a["add_playlist_items"] = {"status": "STATUS_SUCCEEDED"}
    a["get_playlist"] = {"id": "p", "tracks": [SONG, {"videoId": "v2"}]}
    a["remove_playlist_items"] = "STATUS_SUCCEEDED"
    a["get_song"] = TRACKED_SONG
    resp = requests.Response()
    resp.status_code = 204
    a["add_history_item"] = resp
    world.configure()
    assert api.call("rate_song", {"video_id": "v1", "rating": "dislike"}) == {}
    assert world.ytm.calls[-1] == ("rate_song", ("v1", LikeStatus.DISLIKE), {})
    assert api.call("create_playlist", {"title": "T"}) == {"id": "PLnew"}
    assert world.ytm.calls[-1][2] == {"description": "", "privacy_status": "PRIVATE"}
    assert api.call("add_playlist_items", {"playlist_id": "p", "video_ids": ["v1"]}) == {}
    out = api.call("remove_playlist_items", {"playlist_id": "p", "video_ids": ["v1", "v2"]})
    assert out == {}
    last: tuple[str, tuple[Any, ...], dict[str, Any]] = world.ytm.calls[-1]
    assert last == (
        "remove_playlist_items",
        ("p", [{"videoId": "v1", "setVideoId": "sv1"}]),
        {},
    )
    assert api.call("add_history_item", {"video_id": "v1"}) == {}


def test_history_skipped_without_tracking_url(world: World) -> None:
    """get_song answers without playbackTracking for some videos (report 1b7963c1bee0)."""
    a = world.ytm.answers
    song: dict[str, Any]
    for song in ({}, {"playbackTracking": {}}, {"playbackTracking": {"videostatsPlaybackUrl": {}}}):
        a["get_song"] = song
        a["add_history_item"] = lambda song: song["playbackTracking"]["videostatsPlaybackUrl"]
        world.configure()
        assert api.call("add_history_item", {"video_id": "v1"}) == {}
    assert ("add_history_item",) not in [c[:1] for c in world.ytm.calls]


def test_library_write_failures(world: World) -> None:
    a = world.ytm.answers
    a["create_playlist"] = {"error": "x"}
    a["add_playlist_items"] = "STATUS_FAILED"
    a["get_playlist"] = {"id": "p", "tracks": [{"videoId": "v9"}]}
    a["get_song"] = TRACKED_SONG
    resp = requests.Response()
    resp.status_code = 500
    a["add_history_item"] = resp
    world.configure()
    assert (
        api.call("create_playlist", {"title": "T", "privacy": "PUBLIC"})["error"]["code"]
        == "extract_failed"
    )
    assert (
        api.call("create_playlist", {"title": "T", "privacy": "nope"})["error"]["code"]
        == "bad_params"
    )
    assert (
        api.call("add_playlist_items", {"playlist_id": "p", "video_ids": ["v"]})["error"]["code"]
        == "extract_failed"
    )
    assert (
        api.call("remove_playlist_items", {"playlist_id": "p", "video_ids": ["v1"]})["error"][
            "code"
        ]
        == "not_found"
    )
    assert api.call("add_history_item", {"video_id": "v"})["error"]["code"] == "network"
    assert (
        api.call("rate_song", {"video_id": "v", "rating": "meh"})["error"]["code"] == "bad_params"
    )


def test_extract_and_search_youtube(world: World) -> None:
    def extract(_y: FakeYDL, url: str, _d: bool) -> dict[str, Any]:
        if url.startswith("https://www.youtube.com/results?search_query=q&"):
            return {"entries": [{"id": "z", "title": "Z"}]}
        return {"url": "https://g/x", "ext": "webm", "title": "T"}

    world.ydl.extractor = extract
    world.configure(ytdlp_path="/f/yt-dlp")
    assert api.call("extract_audio", {"video_id": "abc"})["mime"] == "audio/webm"
    assert api.call("search_youtube", {"query": "q"})["items"][0]["video_id"] == "z"
    assert world.load_calls == ["/f/yt-dlp"]


def test_youtube_download_tags_file(world: World) -> None:
    music = world.tmp / "music"

    def extract(ydl: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        ydl.params["progress_hooks"][0]({"status": "finished"})
        dest = music / "vid.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {
            "title": "Vid",
            "track": "Song",
            "artist": "Art",
            "album": "Alb",
            "duration": 3,
            "requested_downloads": [{"filepath": str(dest)}],
        }

    world.ydl.extractor = extract
    world.http.routes["https://i.ytimg.com/vi/vid/hqdefault.jpg"] = b"\xff\xd8\xffjpeg"
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": "vid"})
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert (done["state"], done["progress"], done["error"]) == ("done", 1.0, None)
    assert tagging.read_m4a(Path(done["path"]))["cover"] == "jpeg"
    item = api.call("downloads_list", {})["items"][0]
    assert item == {
        "path": done["path"],
        "title": "Song",
        "artist": "Art",
        "album": "Alb",
        "duration_s": 3,
        "source": "youtube",
        "video_id": "vid",
        "guid": None,
        **dict.fromkeys(("itag", "audio_track_id", "acont", "filesize", "ai_dub")),
        "added_at": item["added_at"],
        "size_bytes": Path(done["path"]).stat().st_size,
    }
    assert isinstance(item["added_at"], int)


def test_youtube_download_failure_and_no_cover(world: World) -> None:
    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        return {"title": "t"}

    world.ydl.extractor = extract
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": "vid"})
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert done["state"] == "failed"
    assert done["error"].startswith("extract_failed:")
    assert api.call("download_status", {"job_id": "nope"})["error"]["code"] == "not_found"
    assert api.call("download_start", {"source": "ftp"})["error"]["code"] == "bad_params"
