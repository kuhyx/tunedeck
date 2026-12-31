"""YouTube hosts inside tunedeck's own process, even where DNS sinkholes them.

The home DNS (dnsmasq on the PC) answers 0.0.0.0 for www.youtube.com,
youtubei.googleapis.com, i.ytimg.com and friends, so the rest of the phone
stays off YouTube. tunedeck still needs them. Google's front ends serve every
one of those names by SNI from the same addresses as hosts that still
resolve (music.youtube.com, www.google.com), so when a YouTube name comes
back sinkholed (or not at all) this process connects to a front-end address
instead. TLS still verifies the real hostname: nothing else changes, and no
other app on the phone is affected.

The cover images that Flutter loads itself take the same route in Dart:
lib/host/front_end_http.dart.

googlevideo.com is left alone: stream hosts (rrN---sn-....googlevideo.com)
live on their own caches, not the front ends, and they resolve today.
"""

from __future__ import annotations

import ipaddress
import socket
import threading
from collections.abc import Callable, Sequence
from typing import Any

# Names (and their subdomains) re-routed when DNS refuses them.
YOUTUBE_DOMAINS = (
    "youtube.com",
    "youtube-nocookie.com",
    "youtubei.googleapis.com",
    "youtube.googleapis.com",
    "ytimg.com",
    "ggpht.com",
    "yt3.googleusercontent.com",
)
# Hosts that resolve to a Google front end today, tried in order.
FRONT_ENDS = ("music.youtube.com", "www.google.com", "www.googleapis.com")

AddrInfo = list[tuple[Any, ...]]
Resolver = Callable[..., AddrInfo]

_lock = threading.Lock()
_state: dict[str, Resolver | None] = {"original": None}


def is_youtube_host(host: str) -> bool:
    """Whether ``host`` is (a subdomain of) one of :data:`YOUTUBE_DOMAINS`."""
    name = host.lower().rstrip(".")
    return any(name == d or name.endswith(f".{d}") for d in YOUTUBE_DOMAINS)


def _sinkholed(infos: Sequence[tuple[Any, ...]]) -> bool:
    """Tell whether every answer is a blocklist sink (0.0.0.0, ::, loopback)."""
    for info in infos:
        try:
            ip = ipaddress.ip_address(str(info[4][0]).split("%")[0])
        except ValueError:
            return False
        if not (ip.is_unspecified or ip.is_loopback):
            return False
    return True


def resolve(resolver: Resolver, host: Any, *args: Any, **kwargs: Any) -> AddrInfo:
    """``getaddrinfo`` with the front-end fallback for sinkholed YouTube names."""
    if not isinstance(host, str) or not is_youtube_host(host):
        return resolver(host, *args, **kwargs)
    try:
        infos = resolver(host, *args, **kwargs)
    except socket.gaierror:
        infos = []
    if infos and not _sinkholed(infos):
        return infos
    for front in FRONT_ENDS:
        try:
            alt = resolver(front, *args, **kwargs)
        except socket.gaierror:
            continue
        if alt and not _sinkholed(alt):
            return alt
    if infos:
        return infos
    raise socket.gaierror(socket.EAI_NONAME, f"{host}: no address (front ends failed too)")


def install() -> None:
    """Route this process's ``socket.getaddrinfo`` through :func:`resolve` (idempotent)."""
    with _lock:
        if _state["original"] is not None:
            return
        original = socket.getaddrinfo
        _state["original"] = original

        def getaddrinfo(host: Any, *args: Any, **kwargs: Any) -> AddrInfo:
            return resolve(original, host, *args, **kwargs)

        socket.getaddrinfo = getaddrinfo


def uninstall() -> None:
    """Restore the original ``socket.getaddrinfo`` (tests)."""
    with _lock:
        original = _state["original"]
        if original is not None:
            socket.getaddrinfo = original
            _state["original"] = None
