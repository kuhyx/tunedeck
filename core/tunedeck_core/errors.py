"""Typed errors; each carries one of the DOCS-api.md error codes."""

from __future__ import annotations

from typing import ClassVar


class CoreError(Exception):
    """Base class: `code` is what the host sees in {"error": {"code", "message"}}."""

    code: ClassVar[str] = "internal"


class YoutubeUnavailable(CoreError):
    """The host said YouTube is unreachable (a PC that blocks it, Q16)."""

    code = "youtube_unavailable"


class NotLoggedIn(CoreError):
    """The method needs YouTube Music cookies that are absent or incomplete."""

    code = "not_logged_in"


class NetworkError(CoreError):
    """Transport failure or an unusable upstream HTTP answer."""

    code = "network"

    def __init__(self, message: str, status: int | None = None) -> None:
        """`status` is the HTTP status when the server answered (e.g. 404)."""
        super().__init__(message)
        self.status = status


class ExtractFailed(CoreError):
    """yt-dlp/ytmusicapi could not produce what was asked (incl. no yt-dlp)."""

    code = "extract_failed"


class BadParams(CoreError):
    """Unknown method, missing/invalid parameter or configuration."""

    code = "bad_params"


class NotFound(CoreError):
    """The referenced job/item does not exist."""

    code = "not_found"


class Internal(CoreError):
    """Corrupt local state or another bug-shaped failure."""

    code = "internal"


class YtdlpNetworkError(ExtractFailed, NetworkError):
    """A yt-dlp failure the network caused (DNS, refused/reset, timeout, EACCES).

    Reported as `network` like every other transport failure, and still an
    ExtractFailed so the extraction fallbacks and latency logging catch it.
    """

    code = "network"
