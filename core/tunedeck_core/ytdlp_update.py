"""Fetch the newest yt-dlp `master` zipapp (Android; desktop pip-installs instead)."""

from __future__ import annotations

import json
from collections.abc import Callable, Mapping
from pathlib import Path

from tunedeck_core.errors import NetworkError

MASTER_RELEASE_API = "https://api.github.com/repos/yt-dlp/yt-dlp-master-builds/releases/latest"
ZIPAPP_ASSET = "yt-dlp"

HttpGet = Callable[[str, Mapping[str, str] | None], bytes]
HttpDownload = Callable[[str, Path, Callable[[float], None]], None]


def latest_master(http_get: HttpGet) -> tuple[str, str]:
    """Return (tag_name, zipapp download url) of the latest master build."""
    try:
        release = json.loads(http_get(MASTER_RELEASE_API, None))
        tag = str(release["tag_name"])
        assets = release["assets"]
    except (ValueError, KeyError, TypeError) as exc:
        msg = f"unexpected GitHub release answer: {exc}"
        raise NetworkError(msg) from exc
    for asset in assets:
        if asset.get("name") == ZIPAPP_ASSET:
            return tag, str(asset["browser_download_url"])
    msg = f"release {tag} has no {ZIPAPP_ASSET!r} asset"
    raise NetworkError(msg)


def install_zipapp(http_download: HttpDownload, url: str, dest: Path) -> None:
    """Download the zipapp next to `dest` and atomically swap it in."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".new")
    http_download(url, tmp, lambda _fraction: None)
    tmp.replace(dest)
