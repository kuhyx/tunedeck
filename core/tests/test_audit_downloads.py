"""audit_downloads: old YouTube downloads get the original audio track and title."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

import pytest

from tests.conftest import FakeYDL, FakeYtdlpError, World
from tests.test_audiotrack import AI_DUB_EN, GV, ORIGINAL_DE
from tests.test_innertube import _answer
from tests.test_innertube_audiotrack import TRAPPED
from tests.test_untagged_size import TAGS, atom, bare_m4a
from tunedeck_core import api, oembed, tagging
from tunedeck_core.errors import NetworkError
from tunedeck_core.innertube import PLAYER_URL

NEW = b"fresh original audio"
FIELDS = ("itag", "audio_track_id", "acont", "filesize", "ai_dub")
ORIGINAL = json.dumps({"title": "Ein Lied", "author_name": "Kanal"}).encode()


def _f(fid: str, url_x: str, size: int, **extra: Any) -> dict[str, Any]:
    itag = fid.split("-", maxsplit=1)[0]
    url = GV.format(itag=itag, clen=size) + url_x
    base = {"format_id": fid, "url": url, "ext": "m4a", "vcodec": "none", "filesize": size}
    return base | {"acodec": "mp4a.40.2", "protocol": "https"} | extra


def _multi(original_size: int) -> list[dict[str, Any]]:
    dub = {"language": "en-US", "language_preference": 5}
    return [
        _f("140-0", AI_DUB_EN, 77, **dub),
        _f("140-1", ORIGINAL_DE, original_size, language="de-DE", language_preference=10),
    ]


class Lib:
    """One indexed YouTube download (tagged, `served` bytes as YouTube sent it) + fakes."""

    def __init__(self, world: World, formats: list[dict[str, Any]], **entry: Any) -> None:
        self.world = world
        self.formats = formats
        self.fail_download = False
        # retag's oEmbed lookup agrees with the stored title: no fallback /player call.
        world.http.routes.setdefault(oembed.OEMBED_URL, ORIGINAL)
        world.configure()
        music = world.tmp / "music"
        music.mkdir()
        self.song = music / "Old name.m4a"
        self.served = bare_m4a(self.song)
        tagging.tag_m4a(self.song, TAGS)
        self.before = self.song.read_bytes()
        state = world.tmp / "state"
        state.mkdir()
        row = {"path": str(self.song), "title": "Ein Lied", "source": "youtube", "video_id": "vid"}
        rss = {"path": str(music / "ep.mp3"), "title": "Ep", "source": "rss"}
        (music / "ep.mp3").write_bytes(b"mp3")
        self.index = state / "downloads.json"
        self.index.write_text(json.dumps([row | entry, rss]))
        world.ydl.extractor = self._extract

    def _extract(self, ydl: FakeYDL, _url: str, download: bool) -> dict[str, Any]:
        info: dict[str, Any] = {"title": "A Song (translated)", "formats": self.formats}
        if not download:
            return info
        if self.fail_download:
            msg = "HTTP Error 403"
            raise FakeYtdlpError(msg)
        dest = Path(ydl.params["outtmpl"]["default"] % {"id": "vid", "ext": "m4a"})
        bare_m4a(dest)
        dest.write_bytes(dest.read_bytes() + atom(b"free", NEW))  # new bytes, still an MP4
        return info | {"requested_downloads": [{"filepath": str(dest)}], "duration": 3}

    def run(self) -> dict[str, Any]:
        result = api.call("audit_downloads", {})
        assert "error" not in result, result
        return result

    def entry(self) -> dict[str, Any]:
        row: dict[str, Any] = json.loads(self.index.read_text())[0]
        assert row["path"] == str(self.song)
        return row

    def outcomes(self) -> list[str]:
        return [r["outcome"] for r in self.world.latency if r["event"] == "audit"]

    def downloads(self) -> int:
        return sum(1 for _url, download in self.world.ydl.calls if download)


def _counts(checked: int = 1, redownloaded: int = 0, retagged: int = 0, flagged: int = 0) -> Any:
    return {
        "skipped": False,
        "checked": checked,
        "redownloaded": redownloaded,
        "retagged": retagged,
        "flagged": flagged,
    }


def test_stored_original_is_ok_without_touching_youtube(world: World) -> None:
    lib = Lib(world, [], acont="original", itag=140)
    assert lib.run() == _counts()
    assert (lib.outcomes(), world.http.posts, world.ydl.calls) == (["ok"], [], [])
    assert lib.song.read_bytes() == lib.before


def test_single_track_video_is_ok_and_its_fields_are_recorded(world: World) -> None:
    lib = Lib(world, [])
    world.http.post_routes[PLAYER_URL] = _answer()
    assert lib.run() == _counts()
    assert world.ydl.calls == []
    assert {k: lib.entry()[k] for k in FIELDS} == {
        "itag": None,  # the fixture's formats carry no itag
        "audio_track_id": None,
        "acont": None,
        "filesize": None,
        "ai_dub": False,
    }
    assert lib.outcomes() == ["ok"]


def test_multi_track_original_of_the_same_size_is_ok(world: World) -> None:
    lib = Lib(world, [])
    lib.formats = _multi(lib.served)
    world.http.post_routes[PLAYER_URL] = _answer(streamingData=TRAPPED)
    assert lib.run() == _counts()
    assert (lib.downloads(), lib.song.read_bytes()) == (0, lib.before)
    entry = lib.entry()
    assert (entry["acont"], entry["filesize"], entry["ai_dub"]) == ("original", lib.served, False)


def test_saved_dub_is_redownloaded_in_place(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = ORIGINAL
    lib = Lib(world, _multi(5555))  # innertube unrouted: the yt-dlp probe decides
    assert lib.run() == _counts(redownloaded=1)
    assert lib.song.read_bytes().endswith(NEW)
    entry = lib.entry()
    assert (entry["acont"], entry["filesize"], entry["title"]) == ("original", 5555, "Ein Lied")
    assert tagging.read_m4a(lib.song)["title"] == "Ein Lied"
    assert lib.outcomes() == ["redownloaded"]
    assert world.files_changed == 1  # the host re-exports the swapped file
    leftovers = [p.name for p in (world.tmp / "music").iterdir()]
    assert sorted(leftovers) == ["Old name.m4a", "ep.mp3"]
    assert not any((world.tmp / "state").glob("audit-*"))
    events = [r for r in world.latency if r["event"] == "audio_track"]
    assert [e["path"] for e in events] == ["download"]


def test_failed_redownload_leaves_the_old_file(world: World) -> None:
    lib = Lib(world, _multi(5555))
    lib.fail_download = True
    assert lib.run() == _counts()
    assert lib.song.read_bytes() == lib.before
    assert lib.entry().get("acont") is None
    (event,) = [r for r in world.latency if r["event"] == "audit"]
    assert (event["video_id"], event["outcome"]) == ("vid", "failed")
    assert "403" in event["error"]
    assert not any((world.tmp / "state").glob("audit-*"))


def test_rate_limit_stops_probing_for_the_rest_of_the_pass(world: World) -> None:
    lib = Lib(world, _multi(5555))
    rows = json.loads(lib.index.read_text())
    second = world.tmp / "music" / "two.m4a"
    second.write_bytes(lib.before)
    rows.append(rows[0] | {"path": str(second), "video_id": "two"})
    lib.index.write_text(json.dumps(rows))
    world.http.post_routes[PLAYER_URL] = {
        "playabilityStatus": {"reason": "Sign in to confirm you're not a bot"}
    }
    assert lib.run() == _counts(checked=2)
    assert (lib.outcomes(), world.ydl.calls) == (["failed", "failed"], [])
    assert len(world.http.posts) == 1  # the cooldown answers the second track


def test_retag_runs_for_every_youtube_download(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = json.dumps(
        {"title": "Orig", "author_name": "K"}
    ).encode()
    lib = Lib(world, [], acont="original")
    assert lib.run() == _counts(retagged=1)
    assert lib.entry()["title"] == "Orig"
    assert tagging.read_m4a(lib.song)["title"] == "Orig"
    assert world.files_changed == 1


def test_untaggable_file_still_counts_as_checked(world: World) -> None:
    world.http.routes[oembed.OEMBED_URL] = json.dumps(
        {"title": "Orig", "author_name": "K"}
    ).encode()
    lib = Lib(world, [], acont="original")
    lib.song.write_bytes(b"not an mp4")
    assert lib.run() == _counts()
    assert lib.outcomes() == ["ok"]


@pytest.mark.parametrize("stored", [{"acont": "dubbed-auto"}, {"audio_track_id": "en-US.4"}])
def test_stored_multi_track_evidence_beats_a_single_track_answer(
    world: World, stored: dict[str, Any]
) -> None:
    lib = Lib(world, _multi(5555), **stored)
    world.http.post_routes[PLAYER_URL] = _answer()  # this client shows one untagged track
    assert lib.run() == _counts(redownloaded=1)


def test_probe_without_a_formats_list_fails_the_track(world: World) -> None:
    lib = Lib(world, [])
    world.ydl.extractor = lambda _y, _u, _d: {"title": "x"}
    assert lib.run() == _counts()
    assert lib.outcomes() == ["failed"]


def test_ytdlp_single_track_answer_is_ok_without_a_size_match(world: World) -> None:
    lib = Lib(world, [_f("140", "", 9999)])  # innertube unrouted, one untagged format
    assert lib.run() == _counts()
    assert (lib.downloads(), lib.entry()["itag"], lib.entry()["filesize"]) == (0, 140, 9999)


def test_once_runs_a_full_pass_then_skips(world: World) -> None:
    lib = Lib(world, [], acont="original")
    marker = world.tmp / "state" / "audit_v1.done"
    assert api.call("audit_downloads", {"once": True}) == _counts()
    assert marker.is_file()
    skipped = {"skipped": True} | dict.fromkeys(
        ("checked", "redownloaded", "retagged", "flagged"), 0
    )
    assert api.call("audit_downloads", {"once": True}) == skipped
    assert lib.run() == _counts()  # the Settings button always runs
    assert lib.outcomes() == ["ok", "ok"]
    assert world.files_changed == 0  # nothing swapped or retagged: no re-export


def test_a_rate_limited_pass_leaves_no_marker(world: World) -> None:
    Lib(world, [])
    world.http.post_routes[PLAYER_URL] = NetworkError("HTTP 429", status=429)
    assert api.call("audit_downloads", {"once": True}) == _counts()
    assert not (world.tmp / "state" / "audit_v1.done").exists()
