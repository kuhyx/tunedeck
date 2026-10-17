"""`extract_audio`: InnerTube fast path first, yt-dlp as the fallback, both timed."""

from __future__ import annotations

import time
from collections.abc import Callable
from typing import Any

from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.errors import ExtractFailed
from tunedeck_core.innertube import FastPathMiss, RateLimited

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


def extract_audio(core: Core, params: p.Params) -> JsonDict:
    """StreamInfo for a video id.

    `mode` (default `auto`): `auto` = InnerTube, then yt-dlp when that has no
    usable URL; `fast` = InnerTube only (speculative prefetch: a miss is an
    error, never a 20 s yt-dlp run); `ytdlp` = skip InnerTube (retry after the
    fast URL was rejected by the player).
    """
    video_id = p.req_str(params, "video_id")
    mode = p.choice(params, "mode", MODES, "auto")

    def fast() -> JsonDict:
        return core.innertube.extract(video_id)

    def slow() -> JsonDict:
        with core.ytdlp_lock.shared():
            return core.runtime().extract_audio(video_id)

    if mode != "ytdlp":
        try:
            return _timed(core, video_id, "innertube", mode, fast)
        except FastPathMiss, RateLimited:
            if mode == "fast":
                raise
    return _timed(core, video_id, "ytdlp", mode, slow)
