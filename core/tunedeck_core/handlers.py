"""Contract methods for yt-dlp, downloads and RSS (ytmusic ones live in ytmusic.py)."""

from __future__ import annotations

import contextlib
import hashlib
import re
from pathlib import Path, PurePosixPath
from typing import Any
from urllib.parse import urlparse

from tunedeck_core import audiotrack, original_title, rss, shrink, tagging
from tunedeck_core import params as p
from tunedeck_core.core import Core
from tunedeck_core.downloads import Progress
from tunedeck_core.errors import CoreError, ExtractFailed
from tunedeck_core.ytdlp_update import install_zipapp, latest_master

JsonDict = dict[str, Any]
COVER_URL = "https://i.ytimg.com/vi/{}/hqdefault.jpg"
AUDIO_EXTS = {".mp3", ".m4a", ".aac", ".ogg", ".opus", ".oga"}
EXT_BY_MIME = {
    "audio/mp4": ".m4a",
    "audio/x-m4a": ".m4a",
    "audio/aac": ".aac",
    "audio/ogg": ".ogg",
    "audio/opus": ".opus",
}
_UNSAFE = re.compile(r"[^\w\- ]+")


def _version_or_none(core: Core) -> str | None:
    try:
        return core.runtime().version()
    except ExtractFailed:
        return None


def capabilities(core: Core, _params: p.Params) -> JsonDict:
    """Report what this host can do; never touches the network."""
    yt = core.config.youtube_available
    return {"youtube_available": yt, "ytdlp_version": _version_or_none(core) if yt else None}


def ytdlp_version(core: Core, _params: p.Params) -> JsonDict:
    """Return the loaded yt-dlp version, or null when not installed (yet)."""
    return {"version": _version_or_none(core)}


def ytdlp_update(core: Core, _params: p.Params) -> JsonDict:
    """Install the latest master zipapp if newer (no ytdlp_path: desktop pip does it)."""
    path = core.config.ytdlp_path
    if path is None:
        return {"version": core.runtime().version(), "updated": False}
    release = latest_master(core.deps.http_get)
    # Held across the swap: an extraction must not import from a half-replaced
    # zipapp, and two launch-time updates must not race each other.
    with core.ytdlp_lock.exclusive():
        if _version_or_none(core) == release.tag:
            return {"version": release.tag, "updated": False}
        install_zipapp(core.deps.http_get, core.deps.http_download, release, Path(path))
        core.drop_module()
        return {"version": core.runtime().version(), "updated": True}


def _cover(core: Core, video_id: str) -> bytes | None:
    try:
        return core.deps.http_get(COVER_URL.format(video_id), None)
    except CoreError:
        return None


def fetch_youtube(core: Core, video_id: str, dest: Path, progress: Progress) -> JsonDict:
    """Download + tag `video_id` into `dest`; returns its LocalTrack (not indexed yet)."""
    dest.mkdir(parents=True, exist_ok=True)
    with core.ytdlp_lock.shared():
        path, info, choice = core.runtime().download(video_id, dest, lambda f: progress(f * 0.95))
    event = choice.event() if choice else audiotrack.no_track_event()
    core.latency(event="audio_track", video_id=video_id, path="download", **event)
    original = original_title.lookup(core, video_id)  # rule 8: never tag a translation
    title, artist = original_title.download_names(info, original, video_id)
    album = info.get("album")
    tagging.tag_m4a(path, tagging.Tags(title, artist, album, _cover(core, video_id)))
    with contextlib.suppress(CoreError):  # offline: the download still counts
        core.sponsor.save_sidecar(video_id)
    duration = info.get("duration")
    return {
        "path": str(path),
        "title": title,
        "artist": artist,
        "album": album,
        "duration_s": int(duration) if duration is not None else None,
        "source": "youtube",
        "video_id": video_id,
        "guid": None,
        **(choice.local_fields() if choice else dict.fromkeys(audiotrack.LOCAL_FIELDS)),
    }


def _youtube_runner(core: Core, video_id: str) -> Any:
    core.runtime()  # fail fast (ExtractFailed) before a job is queued

    def run(progress: Progress) -> JsonDict:
        return fetch_youtube(core, video_id, core.config.downloads_dir, progress)

    return run


def _episode_path(core: Core, episode: JsonDict) -> Path:
    suffix = PurePosixPath(urlparse(episode["audio_url"]).path).suffix.lower()
    if suffix not in AUDIO_EXTS:
        suffix = EXT_BY_MIME.get(str(episode.get("mime")), ".mp3")
    stem = _UNSAFE.sub("", episode["title"]).strip()[:60] or "episode"
    digest = hashlib.sha1(episode["guid"].encode()).hexdigest()[:8]  # noqa: S324 - name only
    return core.config.downloads_dir / f"{stem}-{digest}{suffix}"


def _rss_runner(core: Core, episode: JsonDict) -> Any:
    def run(progress: Progress) -> JsonDict:
        path = _episode_path(core, episode)
        path.parent.mkdir(parents=True, exist_ok=True)
        core.deps.http_download(episode["audio_url"], path, progress)
        artist = core.rss.feed_title(episode["feed_url"])
        if path.suffix == ".m4a":
            # Podcasts sometimes label MP3s .m4a; the audio still plays untagged.
            with contextlib.suppress(CoreError):
                tagging.tag_m4a(path, tagging.Tags(episode["title"], artist, artist, None))
        return {
            "path": str(path),
            "title": episode["title"],
            "artist": artist,
            "album": artist,
            "duration_s": episode.get("duration_s"),
            "source": "rss",
            "video_id": None,
            "guid": episode["guid"],
        }

    return run


def _episode_param(params: p.Params) -> JsonDict:
    raw = p.req_map(params, "episode")
    for key in ("guid", "feed_url", "audio_url"):
        p.req_str(raw, key)
    raw["title"] = p.opt_str(raw, "title", "") or ""
    return raw


def needs_youtube_for_download(params: p.Params) -> bool:
    """Only YouTube-sourced downloads are gated by youtube_available."""
    return params.get("source") != "rss"


def download_start(core: Core, params: p.Params) -> JsonDict:
    """Queue a download; poll download_status for progress."""
    source = p.choice(params, "source", ("youtube", "rss"))
    if source == "youtube":
        runner = _youtube_runner(core, p.req_str(params, "video_id"))
    else:
        runner = _rss_runner(core, _episode_param(params))
    # Over shrink.LIMIT_BYTES: the background pass re-encodes it once it is indexed.
    return core.downloads.start(runner, after=lambda: shrink.kick(core))


def download_status(core: Core, params: p.Params) -> JsonDict:
    """One DownloadJob."""
    return core.downloads.status(p.req_str(params, "job_id"))


def downloads_list(core: Core, _params: p.Params) -> JsonDict:
    """Finished downloads still on disk."""
    return {"items": core.downloads.local_tracks()}


def rss_search(core: Core, params: p.Params) -> JsonDict:
    """ITunes podcast directory search."""
    return {"items": rss.search_podcasts(core.deps.http_get, p.req_str(params, "query"))}


def rss_subscribe(core: Core, params: p.Params) -> JsonDict:
    """Fetch + validate the feed, then remember it and its episodes."""
    feed, episodes = rss.fetch_feed(core.deps.http_get, p.req_str(params, "feed_url"))
    core.rss.subscribe(feed)
    core.rss.save_episodes(feed["url"], episodes)
    return {"feed": feed}


def rss_unsubscribe(core: Core, params: p.Params) -> JsonDict:
    """Forget a feed (idempotent)."""
    core.rss.unsubscribe(p.req_str(params, "feed_url"))
    return {}


def rss_subscriptions(core: Core, _params: p.Params) -> JsonDict:
    """List subscribed feeds."""
    return {"items": core.rss.subscriptions()}


def rss_episodes(core: Core, params: p.Params) -> JsonDict:
    """Episodes from cache, or fetched when `refresh` or never fetched."""
    url = p.req_str(params, "feed_url")
    cached = None if p.opt_bool(params, "refresh") else core.rss.cached_episodes(url)
    if cached is not None:
        return {"items": cached}
    _feed, episodes = rss.fetch_feed(core.deps.http_get, url)
    core.rss.save_episodes(url, episodes)
    return {"items": episodes}
