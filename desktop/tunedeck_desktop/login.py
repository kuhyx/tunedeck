"""YouTube sign-in: a Google window in the app's own Chrome profile.

kuhy signs in there himself. The wrapper then reads that profile's youtube.com
cookies, and no other site's and no other profile's, with yt-dlp's reader.
"""

from __future__ import annotations

import importlib
import os
import subprocess
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable
    from pathlib import Path

LOGIN_URL = (
    "https://accounts.google.com/ServiceLogin?service=youtube"
    "&continue=https%3A%2F%2Fmusic.youtube.com%2F"
)
# Set only once a Google account is signed in to YouTube; the core needs it.
SIGNED_IN = "__Secure-3PAPISID"


def open_window(browser: str, profile: Path) -> None:
    """Show Google's sign-in page in the running app's browser profile."""
    subprocess.Popen(  # noqa: S603 - the launcher's own browser, fixed arguments
        [
            browser,
            f"--app={LOGIN_URL}",
            f"--user-data-dir={profile}",
            "--password-store=basic",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env=dict(os.environ),
    )


def read_profile(profile: Path) -> Iterable[Any]:
    """Every cookie of `profile` (yt-dlp is on the path once core loaded it)."""
    cookies = importlib.import_module("yt_dlp.cookies")
    try:
        jar: Iterable[Any] = cookies.extract_cookies_from_browser(
            "chromium", str(profile), keyring="BASICTEXT"
        )
    except FileNotFoundError:  # the browser has not written any cookie yet
        return []
    return jar


def cookie_header(
    profile: Path, read: Callable[[Path], Iterable[Any]] = read_profile
) -> str | None:
    """Build the `Cookie:` header for YouTube; None before the sign-in is done."""
    found = {
        c.name: c.value
        for c in read(profile)
        if c.domain.lstrip(".") in {"youtube.com", "music.youtube.com"}
    }
    if SIGNED_IN not in found:
        return None
    return "; ".join(f"{name}={value}" for name, value in found.items())


def with_login(
    core_call: Callable[[str, dict[str, Any]], dict[str, Any]],
    profile: Path,
    browser: str | None,
    show: Callable[[str, Path], None] = open_window,
    header: Callable[[Path], str | None] = cookie_header,
) -> Callable[[str, dict[str, Any]], dict[str, Any]]:
    """Add the host's own `login_open` and `login_poll` to the core's methods.

    `login_poll` hands the cookies to the core as soon as the sign-in is done
    and answers as `auth_set_cookies` does; they never reach the web page.
    """

    def call(method: str, params: dict[str, Any]) -> dict[str, Any]:
        if method == "login_open":
            if browser is None:
                message = "no browser to sign in with"
                return {"error": {"code": "internal", "message": message}}
            show(browser, profile)
            return {}
        if method == "login_poll":
            cookies = header(profile)
            if cookies is None:
                return {"logged_in": False}
            return core_call("auth_set_cookies", {"cookies": cookies})
        return core_call(method, params)

    return call
