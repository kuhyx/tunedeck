"""InnerTube fast path never hands out an AI dub while a client may have the original."""

from __future__ import annotations

from typing import Any

import pytest

from tests.conftest import World
from tests.test_audiotrack import AI_DUB_EN, PROTO_AI_DUB_EN, PROTO_ORIGINAL_DE
from tests.test_innertube import _answer, _tube
from tunedeck_core.innertube import FastPathMiss, OnlyAiDub

M4A = 'audio/mp4; codecs="mp4a.40.2"'
TRAP = {"displayName": "English (United States) (default)", "id": "en-US.4", "audioIsDefault": True}
GERMAN = {"displayName": "German (Germany)", "id": "de-DE.3", "audioIsDefault": False}


def _fmt(itag: int, url: str, xtags: str | None = None, **extra: Any) -> dict[str, Any]:
    fmt: dict[str, Any] = {"itag": itag, "mimeType": M4A, "url": url, "bitrate": 130, **extra}
    if xtags is not None:
        fmt["xtags"] = xtags
    return fmt


def _streaming(*formats: dict[str, Any]) -> dict[str, Any]:
    return {"adaptiveFormats": list(formats)}


AI_ONLY = _streaming(_fmt(140, "https://g/dub", PROTO_AI_DUB_EN, audioTrack=TRAP))
TRAPPED = _streaming(
    # The default track is the AI dub and has the higher bitrate: still loses.
    _fmt(140, "https://g/dub", PROTO_AI_DUB_EN, audioTrack=TRAP, bitrate=999),
    _fmt(140, "https://g/orig", PROTO_ORIGINAL_DE, audioTrack=GERMAN),
)


def test_default_ai_dub_loses_to_the_original(world: World) -> None:
    tube, _ = _tube(world, _answer(streamingData=TRAPPED))
    info = tube.extract("abc")
    assert (info["url"], info["ai_dub"]) == ("https://g/orig", False)
    event = info["audio_track"]
    assert event["chosen"]["acont"] == "original"
    assert event["chosen"]["track_id"] == "de-DE.3"
    assert [o["acont"] for o in event["offered"]] == ["dubbed-auto", "original"]
    assert event["ai_dub"] is False


def test_url_xtags_alone_are_enough(world: World) -> None:
    dub_url = "https://g/dub?xtags=" + AI_DUB_EN.split("=", 1)[1]
    streaming = _streaming(_fmt(140, dub_url, bitrate=999), _fmt(251, "https://g/single"))
    tube, _ = _tube(world, _answer(streamingData=streaming))
    assert tube.extract("abc")["url"] == "https://g/single"


def test_ai_dub_only_client_is_a_miss_and_the_next_client_is_tried(world: World) -> None:
    def answer(body: dict[str, Any], _headers: dict[str, str]) -> dict[str, Any]:
        first = body["context"]["client"]["clientName"] == "VISIONOS"
        return _answer(streamingData=AI_ONLY if first else TRAPPED)

    tube, _ = _tube(world, answer)
    info = tube.extract("abc")
    assert (info["url"], info["ai_dub"]) == ("https://g/orig", False)
    assert len(world.http.posts) == 2


def test_every_client_ai_dub_only_raises_with_the_dub_kept(world: World) -> None:
    tube, _ = _tube(world, _answer(streamingData=AI_ONLY))
    with pytest.raises(OnlyAiDub, match="only AI-dubbed audio") as caught:
        tube.extract("abc")
    assert isinstance(caught.value, FastPathMiss)  # extract_audio then tries yt-dlp
    assert (caught.value.info["url"], caught.value.info["ai_dub"]) == ("https://g/dub", True)
    assert caught.value.info["audio_track"]["ai_dub"] is True
    assert len(world.http.posts) == 2


def test_dub_is_kept_even_when_a_later_client_misses(world: World) -> None:
    def answer(body: dict[str, Any], _headers: dict[str, str]) -> dict[str, Any]:
        if body["context"]["client"]["clientName"] == "VISIONOS":
            return _answer(streamingData=AI_ONLY)
        return _answer(playabilityStatus={"status": "ERROR", "reason": "x"})

    tube, _ = _tube(world, answer)
    with pytest.raises(OnlyAiDub):
        tube.extract("abc")


def test_hls_manifest_is_live_only_and_cannot_bypass_the_check(world: World) -> None:
    streaming = {**AI_ONLY, "hlsManifestUrl": "https://g/vod.m3u8"}
    tube, _ = _tube(world, _answer(streamingData=streaming))
    with pytest.raises(OnlyAiDub):
        tube.extract("vod")  # not live: the HLS manifest is never handed out


def test_live_logs_an_empty_track_event(world: World) -> None:
    streaming = {"hlsManifestUrl": "https://g/live.m3u8", "adaptiveFormats": []}
    answer = _answer(streamingData=streaming, videoDetails={"title": "L", "isLive": True})
    tube, _ = _tube(world, answer)
    info = tube.extract("live")
    assert info["ai_dub"] is False
    assert info["audio_track"] == {"chosen": None, "offered": [], "ai_dub": False}
