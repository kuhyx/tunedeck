"""YouTube's cover images, fetched here for the app's page.

The PC's block covers the image hosts too, and the app's Chrome window obeys
it. Only this process gets past it, so the page asks `/cover` instead.
The allowlist keeps that door to images: it is no general way to YouTube.
"""

from __future__ import annotations

import urllib.request
from typing import TYPE_CHECKING, Any, override
from urllib.error import HTTPError
from urllib.parse import urlsplit

if TYPE_CHECKING:
    from collections.abc import Callable

# The same hosts as coverDomains in lib/host/cover_domains.dart. gstatic (the
# pictures of "Liked songs" and the like) is not blocked, but lets no page read it.
COVER_DOMAINS = (
    "ytimg.com",
    "ggpht.com",
    "yt3.googleusercontent.com",
    "www.gstatic.com",
)
MAX_BYTES = 8 * 1024 * 1024
TIMEOUT_S = 15


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """A redirect could leave the allowlist, so none is followed."""

    @override
    def redirect_request(self, *_args: Any, **_kwargs: Any) -> None:
        return None


_open = urllib.request.build_opener(_NoRedirect).open


def is_cover_url(url: str) -> bool:
    """Whether `url` is https on (a subdomain of) a cover host."""
    try:
        parts = urlsplit(url)
        host, port = (parts.hostname or "").lower(), parts.port
    except ValueError:
        return False
    return (
        parts.scheme == "https"
        and port in {None, 443}
        and any(host == d or host.endswith(f".{d}") for d in COVER_DOMAINS)
    )


def fetch_cover(
    url: str, open_url: Callable[..., Any] = _open
) -> tuple[str, bytes] | None:
    """Return (content type, bytes) of an allowed cover, None when there is none."""
    if not is_cover_url(url):
        return None
    try:
        with open_url(url, timeout=TIMEOUT_S) as response:
            kind = response.headers.get_content_type()
            body = response.read(MAX_BYTES + 1)
    except HTTPError, OSError:
        return None
    if not kind.startswith("image/") or kind == "image/svg+xml":
        return None
    return None if len(body) > MAX_BYTES else (kind, body)
