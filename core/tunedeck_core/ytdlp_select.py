"""yt-dlp `format` callable: the audio-track classifier picks the one format.

yt-dlp accepts a function as its `format` option (`ctx -> formats`; see
YoutubeDL's "format" param), so a single extraction both lists the formats
and uses the classifier's pick: no blind `bestaudio`, and no second
extraction whose positional `-N` format ids could point at another track.
`ctx["formats"]` is sorted worst to best, so the list index is the quality.
"""

from __future__ import annotations

from collections.abc import Iterator, Mapping
from typing import Any

from tunedeck_core import audiotrack as at

PLAIN_PROTOCOLS = frozenset({"https", "http"})


def _has_audio(fmt: Mapping[str, Any]) -> bool:
    return fmt.get("acodec") != "none" and not fmt.get("has_drm")


def _plain_audio_only(fmt: Mapping[str, Any]) -> bool:
    """One progressive audio-only file: no video, HLS, DASH fragments or DRM."""
    return (
        _has_audio(fmt)
        and fmt.get("vcodec") == "none"
        and fmt.get("protocol", "https") in PLAIN_PROTOCOLS
    )


class TrackSelector:
    """Callable `format` for YoutubeDL; `choice` holds what it picked."""

    def __init__(self, *, m4a_only: bool) -> None:
        """`m4a_only`: downloads must be AAC-in-MP4 (Opus cannot be tagged without ffmpeg)."""
        self._m4a_only = m4a_only
        self.choice: at.Choice | None = None

    def _candidates(self, formats: list[Mapping[str, Any]]) -> list[tuple[Any, at.Track]]:
        plain = [f for f in formats if _plain_audio_only(f)]
        if self._m4a_only:
            plain = [f for f in plain if f.get("ext") == "m4a"]
        elif not plain:
            # Live streams only have muxed HLS: take the best format with audio.
            plain = [f for f in formats if _has_audio(f)]
        return [(f, at.ytdlp_track(f)) for f in plain]

    def _quality(self, index: int, fmt: Mapping[str, Any]) -> tuple[bool, int]:
        return fmt.get("ext") == "m4a", index

    def __call__(self, ctx: Mapping[str, Any]) -> Iterator[Mapping[str, Any]]:
        """Yield the chosen format (nothing = yt-dlp's "Requested format is not available")."""
        self.choice = at.choose(self._candidates(list(ctx.get("formats") or [])), self._quality)
        if self.choice is not None:
            yield self.choice.fmt

    def stream_fields(self) -> dict[str, Any]:
        """`ai_dub` + the audio_track event fields for StreamInfo."""
        if self.choice is None:  # yt-dlp answered without selecting (no formats list)
            return {"ai_dub": False, at.AUDIO_TRACK: at.no_track_event()}
        return {"ai_dub": self.choice.ai_dub, at.AUDIO_TRACK: self.choice.event()}
