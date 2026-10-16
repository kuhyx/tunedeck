"""RSS + local download paths through api.call, params edge cases, job executor."""

from __future__ import annotations

import json
import shutil
import threading
from collections.abc import Callable
from pathlib import Path
from typing import Any

import pytest
from mutagen.mp4 import MP4

from tests.conftest import FIXTURES, FakeYDL, World
from tunedeck_core import api, downloads, params, rss, shapes, tagging, timefmt
from tunedeck_core.errors import BadParams
from tunedeck_core.rss_store import RssStore

FEED_URL = "https://f/pod"
FEED_XML = (
    b'<rss version="2.0"><channel><title>Pod</title>'
    b"<item><guid>g1</guid><title>Ep: 1/2</title>"
    b'<enclosure url="https://cdn/ep?id=1" type="audio/mp4"/></item></channel></rss>'
)


def _episode(**over: Any) -> dict[str, Any]:
    ep = {
        "guid": "g1",
        "feed_url": FEED_URL,
        "title": "Ep",
        "audio_url": "https://cdn/a.m4a",
        "published": None,
        "duration_s": 5,
        "mime": None,
    }
    ep.update(over)
    return ep


def test_rss_methods_round_trip(world: World) -> None:
    world.http.routes[FEED_URL] = FEED_XML
    world.http.routes[rss.ITUNES_SEARCH] = json.dumps(
        {"results": [{"feedUrl": FEED_URL, "collectionName": "Pod"}]}
    ).encode()
    world.configure(youtube_available=False)
    assert api.call("rss_search", {"query": "pod"})["items"][0]["url"] == FEED_URL
    eps = api.call("rss_episodes", {"feed_url": FEED_URL})["items"]
    assert eps[0]["mime"] == "audio/mp4"
    assert len(world.http.requests) == 2
    assert api.call("rss_episodes", {"feed_url": FEED_URL})["items"] == eps
    assert len(world.http.requests) == 2
    api.call("rss_episodes", {"feed_url": FEED_URL, "refresh": True})
    assert len(world.http.requests) == 3
    api.call("rss_subscribe", {"feed_url": FEED_URL})
    assert [f["title"] for f in api.call("rss_subscriptions", {})["items"]] == ["Pod"]
    assert api.call("rss_unsubscribe", {"feed_url": FEED_URL}) == {}
    assert api.call("rss_subscriptions", {}) == {"items": []}
    assert (
        api.call("rss_episodes", {"feed_url": FEED_URL, "refresh": 1})["error"]["code"]
        == "bad_params"
    )


def test_rss_download_names_and_m4a_tagging(world: World) -> None:
    world.configure(youtube_available=False)
    core = api._core
    assert core is not None
    world.http.routes["https://cdn/a.m4a"] = (FIXTURES / "silence.m4a").read_bytes()
    world.http.routes["https://cdn/ep?id=1"] = b"\xff\xfbmp3"
    world.http.routes["https://cdn/bad.m4a"] = b"actually mp3"
    good = api.call("download_start", {"source": "rss", "episode": _episode()})
    path = Path(api.call("download_status", {"job_id": good["job_id"]})["path"])
    assert path.suffix == ".m4a"
    assert tagging.read_m4a(path)["title"] == "Ep"
    noext = _episode(guid="g2", title="!!!", audio_url="https://cdn/ep?id=1", mime="audio/mp4")
    job = api.call("download_start", {"source": "rss", "episode": noext})
    named = Path(api.call("download_status", {"job_id": job["job_id"]})["path"])
    assert named.name.startswith("episode-")
    assert named.suffix == ".m4a"
    bad = _episode(guid="g3", audio_url="https://cdn/bad.m4a", title=None)
    job = api.call("download_start", {"source": "rss", "episode": bad})
    assert api.call("download_status", {"job_id": job["job_id"]})["state"] == "done"
    assert len(api.call("downloads_list", {})["items"]) == 3
    path.unlink()
    assert len(api.call("downloads_list", {})["items"]) == 2
    missing = api.call("download_start", {"source": "rss", "episode": {"guid": "x"}})
    assert missing["error"]["code"] == "bad_params"


def test_youtube_download_without_cover_and_odd_crash(world: World) -> None:
    music = world.tmp / "music"

    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        dest = music / "v.m4a"
        shutil.copy(FIXTURES / "silence.m4a", dest)
        return {"title": "T", "requested_downloads": [{"filepath": str(dest)}]}

    world.ydl.extractor = extract
    world.configure()
    job = api.call("download_start", {"source": "youtube", "video_id": "v"})
    done = api.call("download_status", {"job_id": job["job_id"]})
    assert (done["state"], tagging.read_m4a(Path(done["path"]))["cover"]) == ("done", None)

    def crash(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        raise ZeroDivisionError

    world.ydl.extractor = crash
    job = api.call("download_start", {"source": "youtube", "video_id": "v"})
    failed = api.call("download_status", {"job_id": job["job_id"]})
    assert failed["error"] == "internal: ZeroDivisionError: "


def test_spawn_thread_runs_in_background() -> None:
    ran = threading.Event()
    downloads.spawn_thread(ran.set)
    assert ran.wait(5)


def test_tagging_file_without_tags(tmp_path: Path) -> None:
    dest = tmp_path / "a.m4a"
    shutil.copy(FIXTURES / "silence.m4a", dest)
    # Turn the udta box into padding so the file has no tag container at all.
    data = bytearray(dest.read_bytes())
    at = data.find(b"udta")
    data[at : at + 4] = b"free"
    dest.write_bytes(bytes(data))
    assert MP4(dest).tags is None
    tagging.tag_m4a(dest, tagging.Tags("T", "A", None, None))
    assert tagging.read_m4a(dest)["artist"] == "A"


def test_feed_title_lookup(tmp_path: Path) -> None:
    store = RssStore(tmp_path)
    store.subscribe({"url": "a", "title": "A"})
    store.subscribe({"url": "b", "title": ""})
    assert (store.feed_title("a"), store.feed_title("b"), store.feed_title("c")) == (
        "A",
        None,
        None,
    )


def test_params_edge_cases() -> None:
    assert params.opt_int({"n": None}, "n", 7) == 7
    assert timefmt.parse_duration(True) is None
    cases: list[tuple[Callable[[dict[str, Any]], object], dict[str, Any]]] = [
        (lambda q: params.opt_str(q, "k"), {"k": 3}),
        (lambda q: params.opt_bool(q, "k"), {"k": "y"}),
        (lambda q: params.str_list(q, "k"), {"k": []}),
        (lambda q: params.req_map(q, "k"), {"k": [1]}),
    ]
    for fn, raw in cases:
        with pytest.raises(BadParams):
            fn(raw)


def test_skips_malformed_thumbnails_and_enclosures() -> None:
    assert shapes.last_thumbnail({"thumbnails": [{"url": "a"}, {"w": 1}, "x"]}) == "a"
    xml = (
        b'<rss version="2.0"><channel><title>T</title><item><guid>g</guid>'
        b'<enclosure type="audio/mpeg"/><enclosure url="https://a/2.mp3"/></item>'
        b"</channel></rss>"
    )
    _feed, eps = rss.parse_feed(xml, FEED_URL)
    assert eps[0]["audio_url"] == "https://a/2.mp3"
