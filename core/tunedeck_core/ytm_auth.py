"""ytmusicapi browser auth built from a captured cookie string.

ytmusicapi only treats headers as BROWSER auth when an `authorization`
header containing "SAPISIDHASH" is already present (otherwise it assumes
OAuth and raises), and it reads the SAPISID via SimpleCookie, which stops at
the first illegal token. So we derive the initial SAPISIDHASH ourselves and
put `__Secure-3PAPISID` first in the cookie; ytmusicapi re-hashes per request.
"""

from __future__ import annotations

import hashlib
import time
from collections.abc import Callable

import requests
from ytmusicapi import YTMusic
from ytmusicapi.helpers import initialize_headers

from tunedeck_core.cookies import format_cookie_header, parse_cookie_header
from tunedeck_core.errors import NotLoggedIn

SAPISID_COOKIE = "__Secure-3PAPISID"
YTM_ORIGIN = "https://music.youtube.com"


def sapisid_hash(sapisid: str, origin: str, now: int) -> str:
    """Google's SAPISIDHASH: sha1("<ts> <sapisid> <origin>")."""
    digest = hashlib.sha1(f"{now} {sapisid} {origin}".encode()).hexdigest()  # noqa: S324
    return f"SAPISIDHASH {now}_{digest}"


def build_headers(raw_cookie: str, *, authuser: str, now: int) -> dict[str, str]:
    """Return the header dict ytmusicapi accepts as browser auth."""
    pairs = parse_cookie_header(raw_cookie)
    sapisid = pairs.get(SAPISID_COOKIE)
    if not sapisid:
        msg = f"cookies lack {SAPISID_COOKIE}; log in again"
        raise NotLoggedIn(msg)
    headers = dict(initialize_headers())
    headers.update(
        {
            "cookie": format_cookie_header(pairs, first=SAPISID_COOKIE),
            "x-goog-authuser": authuser,
            "origin": YTM_ORIGIN,
            "authorization": sapisid_hash(sapisid, YTM_ORIGIN, now),
        }
    )
    return headers


def make_ytmusic(
    cookie: str | None,
    authuser: str,
    *,
    session: requests.Session | None = None,
    now: Callable[[], float] = time.time,
) -> YTMusic:
    """Build a YTMusic client; unauthenticated when there is no cookie.

    With auth, construction fetches the visitor id (one network GET), so the
    caller builds it lazily and only behind the youtube_available gate.
    """
    if cookie is None:
        return YTMusic(requests_session=session)
    headers = build_headers(cookie, authuser=authuser, now=int(now()))
    return YTMusic(auth=headers, requests_session=session)
