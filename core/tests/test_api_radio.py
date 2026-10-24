"""radio: YouTube Music "Start radio" (watch playlist, radio=True) as Tracks."""

from __future__ import annotations

import json
from typing import Any

from ytmusicapi.exceptions import YTMusicServerError

from tests.conftest import FIXTURES, World
from tunedeck_core import api, shapes

SEED = "4y33h81phKU"


def _fixture() -> dict[str, Any]:
    answer: dict[str, Any] = json.loads((FIXTURES / "watch_playlist_radio.json").read_text())
    return answer


def test_radio_maps_watch_rows_without_seed_or_duplicates(world: World) -> None:
    world.ytm.answers["get_watch_playlist"] = _fixture()
    world.configure()
    out = api.call("radio", {"video_id": SEED})
    assert world.ytm.calls[-1] == (
        "get_watch_playlist",
        (),
        {"videoId": SEED, "playlistId": None, "radio": True, "limit": 25},
    )
    assert out["playlist_id"] == "RDAMVM4y33h81phKU"
    tracks = out["tracks"]
    assert [t["video_id"] for t in tracks] == ["9mWr4c_ig54", "uGcsIdGOuZY", "kJQP7kiw5Fk"]
    foolish, live, despacito = tracks
    assert foolish == {
        "video_id": "9mWr4c_ig54",
        "title": "Foolish Of Me (feat. Jonathan Mendelsohn)",
        "artists": ["Seven Lions", "Jason Ross", "Crystal Skies"],
        "artist_ids": [
            "UCYd2yzYRx7b9FYnBSlbnknA",
            "UCVCD9Iwnqn2ipN9JIF6B-nA",
            "UCTJZESxeZ0J_M7JXyFUVmvA",
        ],
        "album": "Foolish Of Me",
        "duration_s": 187,
        "thumbnail": "https://lh3.googleusercontent.com/foolish=w120-h120",
        "liked": True,
        "set_video_id": None,
        "channel_id": None,
        "live": None,
        "view_count": None,
        "published": None,
    }
    # thumbnail None, length None: still a playable Track, fields just empty.
    assert (live["thumbnail"], live["duration_s"], live["liked"]) == (None, None, None)
    assert (despacito["duration_s"], despacito["liked"]) == (3881, False)
    assert despacito["artist_ids"] == ["UCLp8RBhQHu9wSsq62j_Md6A", None]


def test_radio_extension_passes_playlist_id(world: World) -> None:
    world.ytm.answers["get_watch_playlist"] = {
        "tracks": [{"videoId": "last", "title": "Last"}, {"videoId": "n1", "title": "Next"}],
        "playlistId": "RDAMVMseed",
    }
    world.configure()
    out = api.call("radio", {"video_id": "last", "playlist_id": "RDAMVMseed"})
    assert world.ytm.calls[-1][2]["playlistId"] == "RDAMVMseed"
    assert out == {
        "playlist_id": "RDAMVMseed",
        "tracks": [shapes.watch_track({"videoId": "n1", "title": "Next"})],
    }


def test_radio_playlist_id_is_never_null(world: World) -> None:
    world.ytm.answers["get_watch_playlist"] = {"tracks": [], "playlistId": None}
    world.configure()
    assert api.call("radio", {"video_id": "v1"}) == {"playlist_id": "RDAMVMv1", "tracks": []}
    given = api.call("radio", {"video_id": "v1", "playlist_id": "RDAMVMother"})
    assert given["playlist_id"] == "RDAMVMother"


def test_radio_errors(world: World) -> None:
    world.configure()
    assert api.call("radio", {})["error"]["code"] == "bad_params"

    def boom(**_kw: Any) -> Any:
        msg = "No content returned by the server."
        raise YTMusicServerError(msg)

    world.ytm.answers["get_watch_playlist"] = boom
    assert api.call("radio", {"video_id": "v1"})["error"]["code"] == "network"
    world.configure(youtube_available=False)
    assert api.call("radio", {"video_id": "v1"})["error"]["code"] == "youtube_unavailable"


def test_watch_track_maps_thumbnail_and_length() -> None:
    row = {
        "videoId": "x",
        "title": "T",
        "length": "2:05",
        "thumbnail": [{"url": "s"}, {"url": "l"}],
    }
    assert (shapes.watch_track(row)["duration_s"], shapes.watch_track(row)["thumbnail"]) == (
        125,
        "l",
    )
