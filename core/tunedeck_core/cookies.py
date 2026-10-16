"""Cookie-header parsing and in-memory injection into yt-dlp's cookiejar.

The host hands us a captured `Cookie:` header string. It is never written to
disk here (Android keeps it Keystore-encrypted); yt-dlp gets it in memory.
"""

from __future__ import annotations

from collections.abc import Mapping
from http.cookiejar import Cookie, CookieJar

YOUTUBE_DOMAIN = ".youtube.com"


def parse_cookie_header(raw: str) -> dict[str, str]:
    """Split "a=1; b=2" into an ordered dict; first occurrence of a name wins."""
    pairs: dict[str, str] = {}
    for chunk in raw.split(";"):
        name, sep, value = chunk.strip().partition("=")
        name = name.strip()
        if not sep or not name or name in pairs:
            continue
        pairs[name] = value.strip()
    return pairs


def format_cookie_header(pairs: Mapping[str, str], first: str | None = None) -> str:
    """Join pairs back into a header, optionally moving `first` to the front."""
    keys = list(pairs)
    if first is not None and first in pairs:
        keys.remove(first)
        keys.insert(0, first)
    return "; ".join(f"{k}={pairs[k]}" for k in keys)


def _cookie(name: str, value: str, domain: str) -> Cookie:
    return Cookie(
        version=0,
        name=name,
        value=value,
        port=None,
        port_specified=False,
        domain=domain,
        domain_specified=True,
        domain_initial_dot=domain.startswith("."),
        path="/",
        path_specified=True,
        secure=True,
        expires=None,
        discard=True,
        comment=None,
        comment_url=None,
        rest={},
    )


def inject_cookies(jar: CookieJar, raw: str, domain: str = YOUTUBE_DOMAIN) -> int:
    """Add every pair of `raw` to `jar` for `domain`; returns how many were set."""
    pairs = parse_cookie_header(raw)
    for name, value in pairs.items():
        jar.set_cookie(_cookie(name, value, domain))
    return len(pairs)
