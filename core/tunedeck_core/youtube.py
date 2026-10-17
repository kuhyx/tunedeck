"""All-of-YouTube lists through yt-dlp flat extraction: search filters, channels, playlists."""

from __future__ import annotations

from typing import Any
from urllib.parse import quote_plus

from tunedeck_core import params as p
from tunedeck_core import ytflat
from tunedeck_core.core import Core
from tunedeck_core.errors import ExtractFailed, NotFound

JsonDict = dict[str, Any]
SEARCH_LIMIT = 20
SEARCH_URL = "https://www.youtube.com/results?search_query={}&sp={}"
# YouTube's own search-filter protobufs (type = channel / playlist), URL-encoded once.
SEARCH_SP = {"channels": "EgIQAg%3D%3D", "playlists": "EgIQAw%3D%3D"}
SEARCH_KIND = {"channels": "channel", "playlists": "yt_playlist"}
SEARCH_FILTERS = ("videos", *SEARCH_SP)
CHANNEL_URL = "https://www.youtube.com/channel/{}/{}"
CHANNEL_TABS = {"videos": "videos", "live": "streams", "playlists": "playlists"}
PAGE_SIZE = 50
PLAYLIST_URL = "https://www.youtube.com/playlist?list={}"
# yt-dlp's wording for a channel/playlist that is not there (tab redirect or HTTP 404).
MISSING = ("does not exist", "HTTP Error 404")
NO_SUCH_TAB = "This channel does not have a"


def _flat(core: Core, url: str, items: str | None = None) -> JsonDict:
    with core.ytdlp_lock.shared():
        return core.runtime().flat(url, items)


def search_youtube(core: Core, params: p.Params) -> JsonDict:
    """All of YouTube: videos (ytsearch), or channel / playlist hits (search URL + sp)."""
    query = p.req_str(params, "query")
    kind = p.choice(params, "filter", SEARCH_FILTERS, "videos")
    if kind == "videos":
        with core.ytdlp_lock.shared():
            return {"items": core.runtime().search_youtube(query, SEARCH_LIMIT), "collections": []}
    url = SEARCH_URL.format(quote_plus(query), SEARCH_SP[kind])
    entries = _flat(core, url, f"1-{SEARCH_LIMIT}").get("entries") or []
    return {"items": [], "collections": ytflat.flat_collections(entries, SEARCH_KIND[kind])}


def _channel_tab(core: Core, channel_id: str, tab: str, page: int) -> JsonDict | None:
    """One page of a channel tab; None when the channel has no such tab."""
    url = CHANNEL_URL.format(channel_id, CHANNEL_TABS[tab])
    first = page * PAGE_SIZE + 1
    try:
        return _flat(core, url, f"{first}-{first + PAGE_SIZE - 1}")
    except ExtractFailed as exc:
        if NO_SUCH_TAB in str(exc):
            return None
        if any(marker in str(exc) for marker in MISSING):
            msg = f"no channel {channel_id}: {exc}"
            raise NotFound(msg) from exc
        raise


def channel(core: Core, params: p.Params) -> JsonDict:
    """List a channel's videos / live streams / playlists, PAGE_SIZE per page, newest first."""
    channel_id = p.req_str(params, "channel_id")
    tab = p.choice(params, "tab", CHANNEL_TABS)
    page = p.opt_int(params, "page", 0, minimum=0)
    info = _channel_tab(core, channel_id, tab, page)
    if info is None:
        return {"title": "", "items": [], "collections": [], "next_page": None}
    entries = list(info.get("entries") or [])
    items, collections = [], []
    if tab == "playlists":
        collections = ytflat.flat_collections(entries, "yt_playlist")
    else:
        items = ytflat.flat_tracks(entries)
        # Stable: live-now first, yt-dlp's newest-first order otherwise kept.
        items.sort(key=lambda t: t["live"] is not True)
    return {
        # The tab title is "<channel> - Videos"; the channel name is its own key.
        "title": info.get("channel") or info.get("uploader") or info.get("title") or "",
        "items": items,
        "collections": collections,
        "next_page": page + 1 if len(entries) >= PAGE_SIZE else None,
    }


def browse_playlist(core: Core, playlist_id: str) -> tuple[str, list[JsonDict]]:
    """Every video of a YouTube playlist (browse kind `yt_playlist`)."""
    info = _flat(core, PLAYLIST_URL.format(playlist_id))
    return info.get("title") or "", ytflat.flat_tracks(info.get("entries") or [])
