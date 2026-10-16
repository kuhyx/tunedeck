"""Cookie parsing and ytmusicapi browser-auth derivation (properties + differential)."""

from __future__ import annotations

import hashlib
from http.cookiejar import CookieJar
from typing import Any
from unittest import mock

import pytest
import requests
from hypothesis import given, settings
from hypothesis import strategies as st
from ytmusicapi.auth.auth_parse import determine_auth_type
from ytmusicapi.auth.types import AuthType
from ytmusicapi.helpers import get_authorization, sapisid_from_cookie

from tunedeck_core import cookies, ytm_auth
from tunedeck_core.errors import NotLoggedIn

# RFC 6265 cookie-octet minus "=" so a generated value cannot fake a pair boundary.
COOKIE_OCTETS = "".join(chr(c) for c in range(0x21, 0x7F) if chr(c) not in '",;\\=')
NAME_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"
names = st.text(NAME_CHARS, min_size=1, max_size=12).filter(lambda n: n != ytm_auth.SAPISID_COOKIE)
values = st.text(COOKIE_OCTETS, min_size=0, max_size=20)
sapisids = st.text(NAME_CHARS + "/", min_size=1, max_size=40)


@st.composite
def cookie_headers(draw: st.DrawFn) -> tuple[str, str]:
    others = draw(st.dictionaries(names, values, max_size=6))
    sapisid = draw(sapisids)
    pairs = [*others.items(), (ytm_auth.SAPISID_COOKIE, sapisid)]
    order = draw(st.permutations(pairs))
    sep = draw(st.sampled_from(["; ", ";", " ;  "]))
    return sep.join(f"{k}={v}" for k, v in order), sapisid


def test_parse_cookie_header_examples() -> None:
    raw = " a=1; b = 2 ;; =bad; c=x=y; a=dup; novalue"
    assert cookies.parse_cookie_header(raw) == {"a": "1", "b": "2", "c": "x=y"}


@settings(max_examples=150)
@given(st.dictionaries(names, values, max_size=8))
def test_format_then_parse_round_trips(pairs: dict[str, str]) -> None:
    assert cookies.parse_cookie_header(cookies.format_cookie_header(pairs)) == pairs


def test_format_cookie_header_puts_first_key_first() -> None:
    assert cookies.format_cookie_header({"a": "1", "b": "2"}, first="b") == "b=2; a=1"
    assert cookies.format_cookie_header({"a": "1"}, first="zz") == "a=1"


@settings(max_examples=100)
@given(st.dictionaries(names, values, max_size=6))
def test_inject_cookies_puts_every_pair_in_jar(pairs: dict[str, str]) -> None:
    jar = CookieJar()
    count = cookies.inject_cookies(jar, cookies.format_cookie_header(pairs))
    got = {c.name: c.value for c in jar}
    assert count == len(pairs)
    assert got == pairs
    assert all(c.domain == ".youtube.com" and c.secure for c in jar)


def test_sapisid_hash_matches_documented_formula() -> None:
    digest = hashlib.sha1(b"1700000000 abc https://music.youtube.com").hexdigest()  # noqa: S324
    assert ytm_auth.sapisid_hash("abc", ytm_auth.YTM_ORIGIN, 1700000000) == (
        f"SAPISIDHASH 1700000000_{digest}"
    )


@settings(max_examples=200)
@given(cookie_headers(), st.integers(min_value=1, max_value=2**33))
def test_headers_are_browser_auth_per_ytmusicapi(case: tuple[str, str], now: int) -> None:
    raw, sapisid = case
    headers = ytm_auth.build_headers(raw, authuser="0", now=now)
    assert determine_auth_type(headers) is AuthType.BROWSER  # type: ignore[arg-type]
    assert sapisid_from_cookie(headers["cookie"]) == sapisid
    with mock.patch("ytmusicapi.helpers.time.time", return_value=float(now)):
        assert headers["authorization"] == get_authorization(f"{sapisid} {ytm_auth.YTM_ORIGIN}")
    assert headers["x-goog-authuser"] == "0"
    assert headers["origin"] == ytm_auth.YTM_ORIGIN


def test_sapisid_first_survives_a_cookie_simplecookie_chokes_on() -> None:
    # SimpleCookie stops parsing at the first illegal token; ours must not care.
    raw = 'weird=a"b; __Secure-3PAPISID=ok1'
    headers = ytm_auth.build_headers(raw, authuser="1", now=5)
    assert sapisid_from_cookie(headers["cookie"]) == "ok1"
    assert headers["x-goog-authuser"] == "1"


def test_build_headers_without_sapisid_is_not_logged_in() -> None:
    with pytest.raises(NotLoggedIn, match="__Secure-3PAPISID"):
        ytm_auth.build_headers("SID=1; HSID=2", authuser="0", now=1)


class _VisitorSession(requests.Session):
    def __init__(self) -> None:
        super().__init__()
        self.urls: list[str] = []

    def get(self, url: str | bytes, **kwargs: Any) -> requests.Response:
        del kwargs
        self.urls.append(str(url))
        resp = requests.Response()
        resp.status_code = 200
        resp._content = b'ytcfg.set({"VISITOR_DATA": "vis"});'
        return resp


def test_make_ytmusic_builds_a_real_browser_client() -> None:
    session = _VisitorSession()
    client = ytm_auth.make_ytmusic(
        "__Secure-3PAPISID=zz; SID=1", "0", session=session, now=lambda: 10.0
    )
    assert client.auth_type is AuthType.BROWSER
    assert client.sapisid == "zz"
    assert session.urls == ["https://music.youtube.com"]


def test_make_ytmusic_without_cookie_is_unauthenticated() -> None:
    client = ytm_auth.make_ytmusic(None, "0")
    assert client.auth_type is AuthType.UNAUTHORIZED
