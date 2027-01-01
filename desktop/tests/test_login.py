"""Only YouTube's cookies of the app's own profile leave the sign-in window."""

from __future__ import annotations

import sys
from types import SimpleNamespace
from typing import TYPE_CHECKING, Any

from tunedeck_desktop.login import cookie_header, read_profile, with_login

if TYPE_CHECKING:
    from pathlib import Path

    import pytest


def _c(domain: str, name: str) -> SimpleNamespace:
    return SimpleNamespace(domain=domain, name=name, value="v")


def test_youtube_cookies_only_and_only_once_signed_in(tmp_path: Path) -> None:
    jar = [_c(".youtube.com", "PREF"), _c(".google.com", "SID")]
    assert cookie_header(tmp_path, lambda _p: jar) is None
    jar.append(_c(".youtube.com", "__Secure-3PAPISID"))
    assert cookie_header(tmp_path, lambda _p: jar) == "PREF=v; __Secure-3PAPISID=v"


def test_the_sign_in_hands_the_cookies_to_the_core(tmp_path: Path) -> None:
    calls: list[tuple[str, dict[str, Any]]] = []
    shown: list[str] = []
    answers = iter([None, "__Secure-3PAPISID=v"])

    def core(method: str, params: dict[str, Any]) -> dict[str, Any]:
        calls.append((method, params))
        return {"logged_in": True}

    call = with_login(
        core,
        tmp_path,
        "/bin/chrome",
        lambda browser, _profile: shown.append(browser),
        lambda _profile: next(answers),
    )
    assert call("login_open", {}) == {}
    assert shown == ["/bin/chrome"]
    assert call("login_poll", {}) == {"logged_in": False}
    assert calls == []
    assert call("login_poll", {}) == {"logged_in": True}
    assert call("home", {"a": 1}) == {"logged_in": True}
    assert calls == [
        ("auth_set_cookies", {"cookies": "__Secure-3PAPISID=v"}),
        ("home", {"a": 1}),
    ]
    assert "error" in with_login(core, tmp_path, None)("login_open", {})


def test_a_fresh_profile_has_no_cookies(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    def missing(*_args: str, **_kwargs: str) -> None:
        raise FileNotFoundError

    fake = SimpleNamespace(extract_cookies_from_browser=missing)
    monkeypatch.setitem(sys.modules, "yt_dlp", SimpleNamespace(cookies=fake))
    monkeypatch.setitem(sys.modules, "yt_dlp.cookies", fake)
    assert cookie_header(tmp_path, read_profile) is None
