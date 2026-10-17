"""yt-dlp runtime: zipapp loading, option building, extract/search/download."""

from __future__ import annotations

import sys
import zipfile
from pathlib import Path
from typing import Any

import pytest

from tests.conftest import COOKIE, FakeYDL, FakeYtdlpError, YdlState, make_fake_module
from tunedeck_core import ytdlp_runtime as rt
from tunedeck_core.errors import ExtractFailed

FAKE_INIT = "class YoutubeDL:\n    def __init__(self, params):\n        self.params = params\n"


def _zipapp(path: Path, version: str) -> Path:
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("yt_dlp/__init__.py", FAKE_INIT)
        zf.writestr("yt_dlp/utils.py", "class YoutubeDLError(Exception):\n    pass\n")
        zf.writestr("yt_dlp/version.py", f"__version__ = {version!r}\n")
    return path


@pytest.fixture
def clean_modules() -> Any:
    saved_path = list(sys.path)
    yield
    for name in [m for m in sys.modules if m == "yt_dlp" or m.startswith("yt_dlp.")]:
        del sys.modules[name]
    sys.path[:] = saved_path


@pytest.mark.usefixtures("clean_modules")
def test_load_zipapp_and_reload_newer(tmp_path: Path) -> None:
    first = _zipapp(tmp_path / "a.zip", "2026.01.01")
    module = rt.load_ytdlp(str(first))
    assert rt.module_version(module) == "2026.01.01"
    second = _zipapp(tmp_path / "b.zip", "2026.02.02")
    module = rt.load_ytdlp(str(second))
    assert rt.module_version(module) == "2026.02.02"
    assert str(first) not in sys.path


@pytest.mark.usefixtures("clean_modules")
def test_reload_after_overwriting_same_path(tmp_path: Path) -> None:
    # ytdlp_update replaces the zipapp in place; zipimport caches its listing.
    path = _zipapp(tmp_path / "yt-dlp", "2026.01.01")
    assert rt.module_version(rt.load_ytdlp(str(path))) == "2026.01.01"
    with zipfile.ZipFile(path, "w") as zf:
        zf.writestr("aaa_padding/README", "x" * 5000)
    with zipfile.ZipFile(path, "a") as zf:
        zf.writestr("yt_dlp/__init__.py", FAKE_INIT + "# newer\n" * 50)
        zf.writestr("yt_dlp/utils.py", "class YoutubeDLError(Exception):\n    pass\n")
        zf.writestr("yt_dlp/version.py", "__version__ = '2026.10.16.123456'\n")
    assert rt.module_version(rt.load_ytdlp(str(path))) == "2026.10.16.123456"


@pytest.mark.usefixtures("clean_modules")
def test_load_missing_zipapp_fails(tmp_path: Path) -> None:
    with pytest.raises(ExtractFailed, match="not installed"):
        rt.load_ytdlp(str(tmp_path / "nope.zip"))


@pytest.mark.usefixtures("clean_modules")
def test_load_installed_package_missing(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(sys, "path", [])
    with pytest.raises(ExtractFailed, match="cannot import"):
        rt.load_ytdlp(None)


def test_build_options_full_and_minimal() -> None:
    cfg = rt.YtdlpConfig(
        js_runtime="quickjs",
        js_runtime_path="/lib/libqjs.so",
        remote_components=("ejs:github",),
        cookiefile="/state/c.txt",
        http_headers={"X-A": "1"},
    )
    opts = rt.build_options(cfg, rt.STREAM_FORMAT)
    assert opts["js_runtimes"] == {"quickjs": {"path": "/lib/libqjs.so"}}
    assert opts["remote_components"] == ["ejs:github"]
    assert opts["cookiefile"] == "/state/c.txt"
    assert opts["http_headers"] == {"X-A": "1"}
    assert opts["format"] == "bestaudio[ext=m4a]/bestaudio"
    bare = rt.build_options(rt.YtdlpConfig(js_runtime="deno"), rt.DOWNLOAD_FORMAT)
    assert bare["js_runtimes"] == {"deno": {}}
    assert not {"cookiefile", "remote_components", "http_headers"} & bare.keys()
    assert "js_runtimes" not in rt.build_options(rt.YtdlpConfig(), "x")


def _runtime(state: YdlState, cookie: str | None = COOKIE) -> rt.YtdlpRuntime:
    return rt.YtdlpRuntime(make_fake_module(state), rt.YtdlpConfig(), cookie)


def test_extract_audio_maps_stream_info() -> None:
    state = YdlState(
        extractor=lambda _y, _u, _d: {
            "url": "https://rr1.googlevideo.com/x",
            "http_headers": {"User-Agent": "UA"},
            "title": "Song",
            "duration": 61.7,
            "thumbnail": "https://i.ytimg.com/t.jpg",
            "ext": "m4a",
        }
    )
    info = _runtime(state).extract_audio("abc")
    assert info == {
        "url": "https://rr1.googlevideo.com/x",
        "headers": {"User-Agent": "UA"},
        "title": "Song",
        "duration_s": 61,
        "thumbnail": "https://i.ytimg.com/t.jpg",
        "mime": "audio/mp4",
    }
    assert state.calls == [("https://www.youtube.com/watch?v=abc", False)]
    jar = {c.name: c.value for c in state.instances[0].cookiejar}
    assert jar["__Secure-3PAPISID"] == "sapi/sid-1"


def test_extract_audio_sparse_info_and_no_cookie() -> None:
    state = YdlState(extractor=lambda _y, _u, _d: {"url": "u", "ext": "weird"})
    info = _runtime(state, cookie=None).extract_audio("v")
    assert info == {
        "url": "u",
        "headers": {},
        "title": "",
        "duration_s": None,
        "thumbnail": None,
        "mime": None,
    }
    assert list(state.instances[0].cookiejar) == []


def test_extract_without_url_and_ytdlp_error_fail() -> None:
    state = YdlState(extractor=lambda _y, _u, _d: {"title": "t"})
    with pytest.raises(ExtractFailed, match="no stream"):
        _runtime(state).extract_audio("v")

    def boom(_y: FakeYDL, _u: str, _d: bool) -> dict[str, Any]:
        raise FakeYtdlpError("Sign in to confirm")

    with pytest.raises(ExtractFailed, match="Sign in"):
        _runtime(YdlState(extractor=boom)).extract_audio("v")


def test_search_youtube_flat_entries() -> None:
    entries = [
        {
            "id": "a1",
            "title": "One",
            "duration": 200,
            "channel": "Chan",
            "channel_id": "UCchan",
            "live_status": "is_live",
            "thumbnails": [{"url": "s"}, {"url": "big"}],
        },
        {"id": "b2", "title": "Two", "uploader": "Up", "live_status": "was_live"},
        {"title": "no id"},
    ]
    state = YdlState(extractor=lambda _y, _u, _d: {"entries": entries})
    items = _runtime(state).search_youtube("lofi", 5)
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
        },
    ]
    empty = YdlState(extractor=lambda _y, _u, _d: {})
    assert _runtime(empty).search_youtube("x", 1) == []


def _downloader(path: Path, ext_ok: bool = True) -> YdlState:
    def extract(ydl: FakeYDL, _url: str, download: bool) -> dict[str, Any]:
        assert download
        hook = ydl.params["progress_hooks"][0]
        hook({"status": "downloading", "downloaded_bytes": 5, "total_bytes": 10})
        hook({"status": "downloading", "downloaded_bytes": 5, "total_bytes_estimate": 20})
        hook({"status": "downloading", "downloaded_bytes": 5})
        hook({"status": "finished"})
        target = path if ext_ok else path.with_suffix(".webm")
        target.write_bytes(b"x")
        return {"title": "T", "requested_downloads": [{"filepath": str(target)}]}

    return YdlState(extractor=extract)


def test_download_reports_progress_and_path(tmp_path: Path) -> None:
    seen: list[float] = []
    state = _downloader(tmp_path / "abc.m4a")
    path, info = _runtime(state).download("abc", tmp_path, seen.append)
    assert path == tmp_path / "abc.m4a"
    assert info["title"] == "T"
    assert seen == [0.5, 0.25, 1.0]
    params = state.instances[0].params
    assert params["format"] == "bestaudio[ext=m4a]"
    assert params["outtmpl"] == {"default": str(tmp_path / "%(id)s.%(ext)s")}


def test_download_rejects_non_m4a_and_missing_path(tmp_path: Path) -> None:
    with pytest.raises(ExtractFailed, match=r"\.m4a"):
        _runtime(_downloader(tmp_path / "a.m4a", ext_ok=False)).download(
            "a", tmp_path, lambda _p: None
        )
    nopath = YdlState(extractor=lambda _y, _u, _d: {"title": "t"})
    with pytest.raises(ExtractFailed, match="no file"):
        _runtime(nopath).download("a", tmp_path, lambda _p: None)


def test_version_reads_module() -> None:
    assert _runtime(YdlState()).version() == "2026.10.15.1"


def test_cookiefile_wins_over_in_memory_cookie() -> None:
    state = YdlState(extractor=lambda _y, _u, _d: {"url": "u"})
    runtime = rt.YtdlpRuntime(make_fake_module(state), rt.YtdlpConfig(cookiefile="/c.txt"), COOKIE)
    runtime.extract_audio("v")
    assert list(state.instances[0].cookiejar) == []
    assert state.instances[0].params["cookiefile"] == "/c.txt"
