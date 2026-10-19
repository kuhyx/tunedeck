"""yt-dlp path: the classifier picks the format (stream and download), never `bestaudio`."""

from __future__ import annotations

from pathlib import Path
from typing import Any

import pytest

from tests.conftest import FakeYDL, YdlState, make_fake_module
from tests.test_audiotrack import AI_DUB_EN, GV, ORIGINAL_DE
from tunedeck_core import ytdlp_runtime as rt
from tunedeck_core.errors import ExtractFailed

ORIGINAL_DRC = "&xtags=acont%3Doriginal%3Adrc%3D1%3Alang%3Dde-DE"


def _f(format_id: str, ext: str, url_x: str = "", **extra: Any) -> dict[str, Any]:
    itag = format_id.split("-", maxsplit=1)[0]
    return {
        "format_id": format_id,
        "url": GV.format(itag=itag, clen=1000 + int(itag)) + url_x,
        "ext": ext,
        "vcodec": "none",
        "acodec": "opus" if ext == "webm" else "mp4a.40.2",
        "protocol": "https",
        "http_headers": {"User-Agent": "UA-" + format_id},
        "filesize": 1000 + int(itag),
        **extra,
    }


# Shaped like `yt-dlp -F` on a video whose hl=en default is the AI English dub,
# in yt-dlp's worst-to-best order (opus 251 sorts above m4a 140).
DUB = {"language": "en-US", "language_preference": 5}
DE = {"language": "de-DE", "language_preference": 10}
TRAP = [
    _f("137", "mp4", vcodec="avc1.640028", acodec="none"),
    _f("140-0", "m4a", AI_DUB_EN, format_note="English (United States) (default), medium", **DUB),
    _f("140-1", "m4a", ORIGINAL_DE, format_note="German (Germany) original, medium", **DE),
    _f("140-drc", "m4a", ORIGINAL_DRC, format_note="German original, medium, DRC", **DE),
    _f("234", "mp4", format_note="dubbed-auto", protocol="m3u8_native", language="en"),
    _f("251-0", "webm", AI_DUB_EN, **DUB),
    _f("251-1", "webm", ORIGINAL_DE, **DE),
    _f("251-2", "webm", ORIGINAL_DE, has_drm=True, **DE),
]
AI_ONLY = [_f("251-0", "webm", AI_DUB_EN, **DUB), _f("140-0", "m4a", AI_DUB_EN, **DUB)]


def _state(formats: list[dict[str, Any]], **info: Any) -> YdlState:
    def extract(_y: FakeYDL, _url: str, _download: bool) -> dict[str, Any]:
        return {"title": "Song", "formats": formats, **info}

    return YdlState(extractor=extract)


def _rt(state: YdlState) -> rt.YtdlpRuntime:
    return rt.YtdlpRuntime(make_fake_module(state), rt.YtdlpConfig(), None)


def test_stream_picks_original_m4a_not_the_default_dub() -> None:
    state = _state(TRAP)
    info = _rt(state).extract_audio("abc")
    assert info["url"] == TRAP[2]["url"]
    assert (info["mime"], info["headers"], info["ai_dub"]) == (
        "audio/mp4",
        {"User-Agent": "UA-140-1"},
        False,
    )
    event = info["audio_track"]
    assert (event["chosen"]["itag"], event["chosen"]["acont"], event["ai_dub"]) == (
        140,
        "original",
        False,
    )
    assert {o["itag"] for o in event["offered"]} == {140, 251}  # no video, HLS or DRM
    assert callable(state.instances[0].params["format"])
    assert state.calls == [("https://www.youtube.com/watch?v=abc", False)]  # one extraction


def test_stream_only_ai_dub_still_plays_flagged() -> None:
    info = _rt(_state(AI_ONLY)).extract_audio("abc")
    assert (info["url"], info["ai_dub"]) == (AI_ONLY[1]["url"], True)
    assert info["audio_track"]["chosen"]["acont"] == "dubbed-auto"


def test_live_falls_back_to_the_best_format_with_audio() -> None:
    muxed = [
        _f("91", "mp4", vcodec="avc1", protocol="m3u8_native"),
        _f("95", "mp4", vcodec="avc1", protocol="m3u8_native"),
        _f("96", "mp4", vcodec="avc1", acodec="none", protocol="m3u8_native"),
    ]
    info = _rt(_state(muxed, is_live=True)).extract_audio("live")
    assert (info["url"], info["live"], info["ai_dub"]) == (muxed[1]["url"], True, False)
    assert info["mime"] == "application/x-mpegURL"


def test_stream_with_no_audio_at_all_fails() -> None:
    video_only = [_f("137", "mp4", vcodec="avc1", acodec="none")]
    with pytest.raises(ExtractFailed, match="Requested format"):
        _rt(_state(video_only)).extract_audio("abc")


def _download_state(formats: list[dict[str, Any]], dest: Path) -> YdlState:
    def extract(_y: FakeYDL, _url: str, download: bool) -> dict[str, Any]:
        assert download
        dest.write_bytes(b"x")
        return {"title": "T", "formats": formats, "requested_downloads": [{"filepath": str(dest)}]}

    return YdlState(extractor=extract)


def test_download_picks_original_m4a_by_format_id(tmp_path: Path) -> None:
    state = _download_state(TRAP, tmp_path / "abc.m4a")
    path, info, choice = _rt(state).download("abc", tmp_path, lambda _p: None)
    assert (path, info["format_id"]) == (tmp_path / "abc.m4a", "140-1")
    assert choice is not None
    assert choice.local_fields() == {
        "itag": 140,
        "audio_track_id": None,  # yt-dlp keeps only audioTrack.id's language part
        "acont": "original",
        "filesize": 1140,
        "ai_dub": False,
    }
    assert len(state.calls) == 1


def test_download_only_ai_dub_is_flagged(tmp_path: Path) -> None:
    state = _download_state(AI_ONLY, tmp_path / "abc.m4a")
    _, info, choice = _rt(state).download("abc", tmp_path, lambda _p: None)
    assert info["format_id"] == "140-0"
    assert choice is not None
    assert choice.ai_dub


def test_download_needs_an_m4a_track(tmp_path: Path) -> None:
    opus_only = [_f("251-1", "webm", ORIGINAL_DE, **DE)]
    with pytest.raises(ExtractFailed, match="Requested format"):
        _rt(_download_state(opus_only, tmp_path / "a.m4a")).download("a", tmp_path, lambda _p: None)
