"""yt-dlp failures caused by the network surface as `network`, not `extract_failed`.

The exception shapes copy yt-dlp master (2026-10): `_request_webpage` raises
`ExtractorError(errmsg, cause=TransportError)` from inside the `except`, so
its `exc_info` holds the TransportError; `YoutubeDL.trouble` re-raises that as
`DownloadError(message, exc_info)`. TransportError.cause is the urllib3 /
socket error the request handler caught.
"""

from __future__ import annotations

import socket
import sys
from typing import Any

import pytest

from tests.conftest import FakeYDL, FakeYtdlpError, World
from tunedeck_core import api
from tunedeck_core.errors import ExtractFailed, NetworkError
from tunedeck_core.ytdlp_errors import classify


class TransportError(FakeYtdlpError):
    """Stands in for yt_dlp.networking.exceptions.TransportError."""

    def __init__(self, msg: str, cause: Exception | None = None) -> None:
        super().__init__(msg)
        self.cause = cause


class HTTPError(FakeYtdlpError):
    """yt-dlp's HTTPError: the server answered, so not a connection problem."""


class NameResolutionError(OSError):
    """urllib3's NameResolutionError (an OSError subclass, matched by name)."""


class DownloadError(FakeYtdlpError):
    """yt-dlp's DownloadError carrying the original exc_info."""

    def __init__(self, msg: str, exc_info: Any = None) -> None:
        super().__init__(msg)
        self.exc_info = exc_info


def _wrapped(cause: Exception, msg: str = "ERROR: [youtube] abc: Unable to download") -> Exception:
    """DownloadError(ExtractorError(cause=...)) built the way yt-dlp builds it."""
    try:
        raise cause  # noqa: TRY301 - capture exc_info like yt-dlp does
    except Exception:  # noqa: BLE001 - any cause
        return DownloadError(msg, sys.exc_info())


GAI = socket.gaierror(7, "No address associated with hostname")


@pytest.mark.parametrize(
    "exc",
    [
        _wrapped(TransportError("Failed to resolve", cause=GAI)),
        _wrapped(TransportError("x", cause=NameResolutionError("music.youtube.com"))),
        _wrapped(TransportError("[Errno 13] Permission denied")),
        _wrapped(ConnectionRefusedError(111, "Connection refused")),
        _wrapped(ConnectionResetError(104, "Connection reset by peer")),
        _wrapped(TimeoutError("timed out")),
        _wrapped(GAI),
        TransportError("Unable to download webpage", cause=GAI),
        # exc_info dropped (DownloadError(msg) without it): the text decides.
        DownloadError(
            "ERROR: [youtube] abc: Unable to download API page: "
            "[Errno 7] No address associated with hostname (caused by "
            "TransportError('[Errno 7] No address associated with hostname'))"
        ),
        DownloadError(
            "ERROR: Unable to download webpage: <urlopen error [Errno -3] "
            "Temporary failure in name resolution>"
        ),
        DownloadError(
            "ERROR: unable to download video data: Failed to establish a new "
            "connection: [Errno 13] Permission denied"
        ),
        socket.gaierror(-2, "Name or service not known"),
    ],
)
def test_network_caused_failures_are_network(exc: Exception) -> None:
    err = classify(exc)
    assert isinstance(err, NetworkError)
    assert err.code == "network"
    assert isinstance(err, ExtractFailed), "every `except ExtractFailed` still sees it"
    assert str(err) == str(exc), "the raw text (Errno markers) is passed through"


@pytest.mark.parametrize(
    "exc",
    [
        FakeYtdlpError("ERROR: [youtube] abc: Video unavailable"),
        FakeYtdlpError("ERROR: [youtube:tab] UCchan: Unable to download API page"),
        _wrapped(HTTPError("HTTP Error 403: Forbidden")),
        # A file permission error while writing a download is not the network.
        _wrapped(PermissionError(13, "Permission denied")),
        DownloadError("ERROR: unable to open for writing: [Errno 13] Permission denied"),
    ],
)
def test_other_failures_stay_extract_failed(exc: Exception) -> None:
    err = classify(exc)
    assert type(err) is ExtractFailed
    assert err.code == "extract_failed"


def test_a_cyclic_cause_chain_terminates() -> None:
    a = FakeYtdlpError("a")
    b = FakeYtdlpError("b")
    a.__context__ = b
    b.__context__ = a
    assert type(classify(a)) is ExtractFailed


def test_api_reports_offline_youtube_as_network(world: World) -> None:
    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        raise _wrapped(TransportError("Failed to resolve 'www.youtube.com'", cause=GAI))

    world.ydl.extractor = extract
    world.configure()
    out = api.call("search_youtube", {"query": "x"})
    assert out["error"]["code"] == "network"
    assert "Unable to download" in out["error"]["message"]


def test_api_reports_raw_socket_errors_from_ytdlp_as_network(world: World) -> None:
    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        raise GAI

    world.ydl.extractor = extract
    world.configure()
    assert api.call("search_youtube", {"query": "x"})["error"]["code"] == "network"


def test_a_raw_file_error_from_ytdlp_is_not_network(world: World) -> None:
    def extract(_y: FakeYDL, _url: str, _d: bool) -> dict[str, Any]:
        raise PermissionError(13, "Permission denied")

    world.ydl.extractor = extract
    world.configure()
    assert api.call("search_youtube", {"query": "x"})["error"]["code"] == "internal"
