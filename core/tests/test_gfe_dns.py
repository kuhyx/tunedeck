"""gfe_dns: sinkholed YouTube names fall back to a Google front-end address."""

from __future__ import annotations

import socket
from typing import Any

import pytest

from tunedeck_core import gfe_dns

GFE = "142.251.154.4"


def _info(ip: str) -> list[tuple[Any, ...]]:
    family = socket.AF_INET6 if ":" in ip else socket.AF_INET
    return [(family, socket.SOCK_STREAM, 6, "", (ip, 443))]


def _resolver(table: dict[str, str | None]) -> gfe_dns.Resolver:
    calls: list[str] = []

    def resolver(host: str, *_args: Any, **_kw: Any) -> list[tuple[Any, ...]]:
        calls.append(host)
        ip = table.get(host)
        if ip is None:
            raise socket.gaierror(socket.EAI_NONAME, host)
        return _info(ip)

    resolver.calls = calls  # type: ignore[attr-defined]
    return resolver


@pytest.mark.parametrize(
    "host",
    [
        "www.youtube.com",
        "youtube.com",
        "youtubei.googleapis.com",
        "i.ytimg.com",
        "YT3.GGPHT.COM.",
        "yt3.googleusercontent.com",
    ],
)
def test_youtube_hosts(host: str) -> None:
    assert gfe_dns.is_youtube_host(host)


@pytest.mark.parametrize(
    "host",
    [
        "rr1---sn-x.googlevideo.com",
        "lh3.googleusercontent.com",
        "notyoutube.com",
        "www.google.com",
        "github.com",
    ],
)
def test_other_hosts(host: str) -> None:
    assert not gfe_dns.is_youtube_host(host)


@pytest.mark.parametrize("sink", ["0.0.0.0", "127.0.0.1", "::", "::1"])  # noqa: S104
def test_sinkholed_youtube_goes_to_front_end(sink: str) -> None:
    r = _resolver({"www.youtube.com": sink, "music.youtube.com": GFE})
    assert gfe_dns.resolve(r, "www.youtube.com", 443) == _info(GFE)


def test_nxdomain_youtube_goes_to_front_end() -> None:
    r = _resolver({"music.youtube.com": None, "www.google.com": GFE})
    assert gfe_dns.resolve(r, "youtubei.googleapis.com", 443) == _info(GFE)


def test_real_answer_is_kept() -> None:
    r = _resolver({"www.youtube.com": "142.250.1.1", "music.youtube.com": GFE})
    assert gfe_dns.resolve(r, "www.youtube.com", 443) == _info("142.250.1.1")
    assert r.calls == ["www.youtube.com"]  # type: ignore[attr-defined]


def test_other_hosts_are_untouched_even_when_sinkholed() -> None:
    r = _resolver({"allegro.pl": "0.0.0.0", "music.youtube.com": GFE})  # noqa: S104
    assert gfe_dns.resolve(r, "allegro.pl", 443) == _info("0.0.0.0")  # noqa: S104


def test_every_front_end_failing_keeps_the_original_error() -> None:
    r = _resolver({})
    with pytest.raises(socket.gaierror):
        gfe_dns.resolve(r, "www.youtube.com", 443)


def test_every_front_end_failing_returns_the_sinkhole() -> None:
    r = _resolver({"www.youtube.com": "0.0.0.0"})  # noqa: S104
    assert gfe_dns.resolve(r, "www.youtube.com", 443) == _info("0.0.0.0")  # noqa: S104


def test_install_patches_socket_once(monkeypatch: pytest.MonkeyPatch) -> None:
    fake = _resolver({"www.youtube.com": "0.0.0.0", "music.youtube.com": GFE})  # noqa: S104
    monkeypatch.setattr(socket, "getaddrinfo", fake)
    gfe_dns.install()
    try:
        patched = socket.getaddrinfo
        gfe_dns.install()
        assert socket.getaddrinfo is patched
        assert socket.getaddrinfo("www.youtube.com", 443) == _info(GFE)
    finally:
        gfe_dns.uninstall()
    assert socket.getaddrinfo is fake
