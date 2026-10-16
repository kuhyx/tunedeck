"""Fetch the newest yt-dlp `master` zipapp (Android; desktop pip-installs instead).

Every download is checked against the release's SHA2-256SUMS before it
replaces the installed zipapp: a truncated or tampered file must never become
the module the core imports.
"""

from __future__ import annotations

import hashlib
import json
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from pathlib import Path

from tunedeck_core.errors import NetworkError

MASTER_RELEASE_API = "https://api.github.com/repos/yt-dlp/yt-dlp-master-builds/releases/latest"
ZIPAPP_ASSET = "yt-dlp"
SUMS_ASSET = "SHA2-256SUMS"

HttpGet = Callable[[str, Mapping[str, str] | None], bytes]
HttpDownload = Callable[[str, Path, Callable[[float], None]], None]


@dataclass(frozen=True)
class Release:
    """The latest master build: its tag and the two assets we need."""

    tag: str
    zipapp_url: str
    sums_url: str


def latest_master(http_get: HttpGet) -> Release:
    """Return the latest master build (NetworkError if the answer is unusable)."""
    try:
        release = json.loads(http_get(MASTER_RELEASE_API, None))
        tag = str(release["tag_name"])
        urls = {str(a["name"]): str(a["browser_download_url"]) for a in release["assets"]}
    except (ValueError, KeyError, TypeError) as exc:
        msg = f"unexpected GitHub release answer: {exc}"
        raise NetworkError(msg) from exc
    for asset in (ZIPAPP_ASSET, SUMS_ASSET):
        if asset not in urls:
            msg = f"release {tag} has no {asset!r} asset"
            raise NetworkError(msg)
    return Release(tag, urls[ZIPAPP_ASSET], urls[SUMS_ASSET])


def expected_sha256(sums: str, asset: str = ZIPAPP_ASSET) -> str:
    """Return the digest listed for `asset` in a `sha256sum`-style file."""
    for line in sums.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[-1].lstrip("*") == asset:  # noqa: PLR2004 - digest + name
            return parts[0].lower()
    msg = f"{SUMS_ASSET} lists no {asset!r}"
    raise NetworkError(msg)


def install_zipapp(
    http_get: HttpGet, http_download: HttpDownload, release: Release, dest: Path
) -> None:
    """Download, verify against SHA2-256SUMS, then atomically swap in `dest`."""
    want = expected_sha256(http_get(release.sums_url, None).decode("utf-8", "replace"))
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".new")
    http_download(release.zipapp_url, tmp, lambda _fraction: None)
    got = hashlib.sha256(tmp.read_bytes()).hexdigest()
    if got != want:
        tmp.unlink(missing_ok=True)
        msg = f"yt-dlp {release.tag}: SHA2-256 mismatch ({got} != {want})"
        raise NetworkError(msg)
    tmp.replace(dest)
