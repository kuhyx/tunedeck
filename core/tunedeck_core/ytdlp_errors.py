"""Which yt-dlp failures the network caused, so they surface as `network`.

yt-dlp wraps a dead connection several layers deep: `DownloadError(msg,
exc_info)` whose exc_info is the `TransportError` an extractor caught, whose
`cause` is the urllib3 / socket error. Types are matched by class name (the
zipapp's classes are loaded at runtime, and urllib3 / requests may be absent),
with a text fallback for the paths that drop the original exception.
"""

from __future__ import annotations

from collections.abc import Iterator

from tunedeck_core.errors import ExtractFailed, YtdlpNetworkError

# Anywhere in an exception's MRO: yt-dlp's TransportError (DNS, refused,
# reset, EACCES on connect, SSL, proxy), urllib3/requests connection errors
# and the socket-level ones. HTTPError is absent on purpose: a server that
# answered 403 / 404 is not a connection problem.
_NETWORK_TYPES = frozenset(
    {
        "TransportError",
        "NameResolutionError",
        "NewConnectionError",
        "ConnectTimeoutError",
        "ReadTimeoutError",
        "ConnectionError",
        "TimeoutError",
        "gaierror",
    }
)

# What the same failures look like as text (lower case). `[Errno 13]` alone is
# not here: a download that cannot write its file says that too.
_NETWORK_TEXT = (
    "(caused by transporterror(",
    "nameresolutionerror",
    "failed to resolve",
    "no address associated with hostname",
    "name or service not known",
    "temporary failure in name resolution",
    "nodename nor servname",
    "getaddrinfo failed",
    "failed to establish a new connection",
    "connection refused",
    "connection reset",
    "network is unreachable",
    "timed out",
)


def _chain(exc: BaseException) -> Iterator[BaseException]:
    """`exc` and everything it wraps (exc_info, cause, __cause__, __context__)."""
    seen: set[int] = set()
    todo = [exc]
    while todo:
        e = todo.pop()
        if id(e) in seen:
            continue
        seen.add(id(e))
        yield e
        info = getattr(e, "exc_info", None)
        inner = info[1] if isinstance(info, tuple) and len(info) > 1 else None
        wrapped = (inner, getattr(e, "cause", None), e.__cause__, e.__context__)
        todo.extend(n for n in wrapped if isinstance(n, BaseException))


def _network_type(e: BaseException) -> bool:
    return any(t.__name__ in _NETWORK_TYPES for t in type(e).__mro__)


def is_network(exc: BaseException) -> bool:
    """Whether a connection failure (not an HTTP answer, not a file) caused `exc`."""
    chain = list(_chain(exc))
    if any(_network_type(e) for e in chain):
        return True
    text = " ".join(str(e) for e in chain).lower()
    return any(marker in text for marker in _NETWORK_TEXT)


def classify(exc: BaseException) -> ExtractFailed:
    """Turn a failed yt-dlp call into its core error, passing the text through."""
    if is_network(exc):
        return YtdlpNetworkError(str(exc))
    return ExtractFailed(str(exc))
