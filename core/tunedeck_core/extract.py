"""`extract_audio`: InnerTube fast path first, yt-dlp as the fallback, both timed.

Every answer also logs an `audio_track` latency event (chosen + offered
tracks, `ai_dub`), so an AI dub that reached the player can be checked.
"""

from __future__ import annotations

import time
from collections.abc import Callable
from typing import Any

from tunedeck_core import audiotrack as at
from tunedeck_core import original_title
from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import ExtractFailed
from tunedeck_core.innertube import FastPathMiss, OnlyAiDub, RateLimited

JsonDict = dict[str, Any]
MODES = ("auto", "fast", "ytdlp")


def _timed(
    core: Core, video_id: str, path: str, mode: str, run: Callable[[], JsonDict]
) -> JsonDict:
    """Run one extraction path; log its duration, path and outcome."""
    started = time.monotonic()
    try:
        info = run()
    except ExtractFailed as exc:
        ms = round((time.monotonic() - started) * 1000)
        core.latency(
            event="extract", video_id=video_id, path=path, mode=mode, ms=ms, error=str(exc)
        )
        raise
    ms = round((time.monotonic() - started) * 1000)
    core.latency(event="extract", video_id=video_id, path=path, mode=mode, ms=ms, ok=True)
    return info


def _logged(core: Core, video_id: str, path: str, info: JsonDict) -> JsonDict:
    """Log the audio_track event the extractor attached; return StreamInfo without it."""
    event = info.pop(at.AUDIO_TRACK, None) or at.no_track_event()
    core.latency(event="audio_track", video_id=video_id, path=path, **event)
    return info


def extract_audio(core: Core, params: p.Params) -> JsonDict:
    """StreamInfo for a video id.

    `mode` (default `auto`): `auto` = InnerTube, then yt-dlp when that has no
    usable URL; `fast` = InnerTube only (speculative prefetch: a miss is an
    error, never a 20 s yt-dlp run); `ytdlp` = skip InnerTube (retry after the
    fast URL was rejected by the player). A client that offers only an AI dub
    is a miss; the dub is played only when yt-dlp has nothing either.
    """
    video_id = p.req_str(params, "video_id")
    mode = p.choice(params, "mode", MODES, "auto")
    # Rule 8: the original title is looked up in parallel, outside the timed paths.
    pending = original_title.Pending(core, video_id)
    return original_title.stream_info(_extract(core, video_id, mode), pending)


def _extract(core: Core, video_id: str, mode: str) -> JsonDict:
    """Run the extraction itself: InnerTube, then yt-dlp, then a held AI dub."""

    def fast() -> JsonDict:
        return core.innertube.extract(video_id, playable=True)

    def slow() -> JsonDict:
        with core.ytdlp_lock.shared():
            return core.runtime().extract_audio(video_id)

    dub: OnlyAiDub | None = None
    if mode != "ytdlp":
        try:
            return _logged(
                core, video_id, "innertube", _timed(core, video_id, "innertube", mode, fast)
            )
        except OnlyAiDub as only:
            if mode == "fast":  # a prefetch must not settle for a dub yt-dlp may beat
                raise
            dub = only
        except FastPathMiss, RateLimited:
            if mode == "fast":
                raise
    try:
        info = _timed(core, video_id, "ytdlp", mode, slow)
    except ExtractFailed:
        if dub is None:
            raise
        return _logged(core, video_id, "innertube", dict(dub.info))
    return _logged(core, video_id, "ytdlp", info)
