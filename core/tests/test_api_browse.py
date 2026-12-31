"""browse: open a search Collection (album, artist, playlist, podcast) as Tracks."""

from __future__ import annotations

from tests.conftest import World
from tests.test_api_youtube import SONG
from tunedeck_core import api


def test_browse_each_kind(world: World) -> None:
    a = world.ytm.answers
    a["get_album"] = {
        "title": "Alb",
        "thumbnails": [{"url": "cover"}],
        "tracks": [{"videoId": "t1", "title": "One"}, {"title": "gone"}],
    }
    a["get_artist"] = {"name": "Art", "songs": {"results": [SONG]}}
    a["get_playlist"] = {"title": "PL", "tracks": [SONG]}
    a["get_podcast"] = {"title": "Pod", "episodes": [{"videoId": "e1", "duration": "25 min"}]}
    world.configure()
    album = api.call("browse", {"browse_id": "MPRE1", "kind": "album"})
    assert album["title"] == "Alb"
    assert [(t["video_id"], t["album"], t["thumbnail"]) for t in album["items"]] == [
        ("t1", "Alb", "cover")
    ]
    assert (
        api.call("browse", {"browse_id": "UC1", "kind": "artist"})["items"][0]["video_id"] == "v1"
    )
    assert world.ytm.calls[-1] == ("get_artist", ("UC1",), {})
    assert api.call("browse", {"browse_id": "VLPL", "kind": "playlist"})["title"] == "PL"
    assert world.ytm.calls[-1] == ("get_playlist", ("VLPL",), {"limit": None})
    pod = api.call("browse", {"browse_id": "MPSP1", "kind": "podcast"})
    assert (pod["title"], pod["items"][0]["duration_s"]) == ("Pod", 1500)
    # A show or "New Episodes" labelled as a playlist: get_playlist cannot read them.
    a["get_playlist"] = KeyError("Unable to find 'contents'")
    a["get_episodes_playlist"] = {"title": "New Episodes", "episodes": [{"videoId": "e2"}]}
    for call, key in (("browse", "browse_id"), ("playlist", "id")):
        for show in ("MPSP1", "VLMPSP1"):
            opened = api.call(call, {key: show, "kind": "playlist"})
            assert [t["video_id"] for t in opened["items"]] == ["e1"]
            assert world.ytm.calls[-1][:2] == ("get_podcast", ("MPSP1",))
        new = api.call(call, {key: "RDPN", "kind": "playlist"})
        assert [t["video_id"] for t in new["items"]] == ["e2"]
    assert new["playlist"]["title"] == "New Episodes"
    a["get_artist"] = {"name": "Quiet"}
    assert api.call("browse", {"browse_id": "UC2", "kind": "artist"}) == {
        "title": "Quiet",
        "items": [],
    }
    assert api.call("browse", {"browse_id": "x", "kind": "song"})["error"]["code"] == ("bad_params")
