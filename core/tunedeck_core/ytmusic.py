"""YouTube Music library reads/writes via ytmusicapi, mapped to contract shapes."""

from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from typing import Any

from ytmusicapi.exceptions import YTMusicServerError
from ytmusicapi.models.content.enums import LikeStatus

from tunedeck_core import params as p
from tunedeck_core import shapes, youtube
from tunedeck_core.core import Core
from tunedeck_core.errors import ExtractFailed, NetworkError, NotFound, NotLoggedIn

JsonDict = dict[str, Any]
SEARCH_FILTERS = ("songs", "albums", "artists", "playlists", "podcasts")
COLLECTION_KIND = {
    "albums": "album",
    "artists": "artist",
    "playlists": "playlist",
    "podcasts": "podcast",
}
RATINGS = {
    "like": LikeStatus.LIKE,
    "dislike": LikeStatus.DISLIKE,
    "indifferent": LikeStatus.INDIFFERENT,
}
PRIVACY = ("PRIVATE", "UNLISTED", "PUBLIC")
SUCCEEDED = "STATUS_SUCCEEDED"
SEARCH_LIMIT = 20
# Personal rows (Listen again, Mixed for you, Your mixes...) come after the first six.
HOME_ROWS = 20
PLAYLIST_LIMIT = 200
NEW_EPISODES = "RDPN"  # the auto-made playlist of followed podcasts
HTTP_OK_MIN, HTTP_OK_MAX = 200, 300
# ytmusicapi's KeyError for an account menu without its account header.
NO_ACCOUNT_HEADER = "Unable to find 'header' using path"


def _authed(core: Core) -> Any:
    if core.cookie is None:
        msg = "log in to YouTube Music first"
        raise NotLoggedIn(msg)
    return core.client()


@contextmanager
def _sign_in_page_is_logged_out() -> Iterator[None]:
    """Dead cookies: YouTube answers "Liked music" with a Sign in page.

    ytmusicapi raises KeyError on it and quotes the page in the message.
    """
    try:
        yield
    except KeyError as exc:
        if "'signInEndpoint'" not in str(exc.args):
            raise
        msg = "YouTube Music asks to sign in again"
        raise NotLoggedIn(msg) from exc


def _check_status(result: object, what: str) -> None:
    status = result.get("status") if isinstance(result, dict) else result
    if status != SUCCEEDED:
        msg = f"{what} failed: {status!r}"
        raise ExtractFailed(msg)


def auth_status(core: Core, _params: p.Params) -> JsonDict:
    """Report login: cookies present AND YouTube accepts them (account lookup).

    Dead cookies get no 401 here: YouTube answers 200 with the signed-out menu,
    which has no account header. Any other missing key is a real break.
    """
    out: JsonDict = {"logged_in": False, "account_name": None}
    if core.cookie is None:
        return out
    try:
        info = core.client().get_account_info()
    except NotLoggedIn, YTMusicServerError:
        return out
    except KeyError as exc:
        if exc.args and str(exc.args[0]).startswith(NO_ACCOUNT_HEADER):
            return out
        raise
    return {"logged_in": True, "account_name": info.get("accountName")}


def auth_set_cookies(core: Core, params: p.Params) -> JsonDict:
    """Adopt a captured Cookie header and report whether it works."""
    core.set_cookie(p.req_str(params, "cookies"))
    return auth_status(core, params)


def auth_logout(core: Core, _params: p.Params) -> JsonDict:
    """Forget cookies (and the persisted copy, if any)."""
    core.set_cookie(None)
    return {}


def search_music(core: Core, params: p.Params) -> JsonDict:
    """YouTube Music catalogue search."""
    query = p.req_str(params, "query")
    kind = p.choice(params, "filter", SEARCH_FILTERS, "songs")
    found = core.client().search(query, filter=kind, limit=SEARCH_LIMIT)
    if kind == "songs":
        return {"items": shapes.tracks(found), "collections": []}
    return {"items": [], "collections": shapes.collections(found, COLLECTION_KIND[kind])}


def _album(client: Any, browse_id: str) -> tuple[str, list[JsonDict]]:
    album = client.get_album(browse_id)
    title = album.get("title") or ""
    cover = shapes.last_thumbnail(album)
    items = shapes.tracks(album.get("tracks") or [])
    for item in items:
        item["album"] = item["album"] or title
        item["thumbnail"] = item["thumbnail"] or cover
    return title, items


def _artist(client: Any, browse_id: str) -> tuple[str, list[JsonDict]]:
    artist = client.get_artist(browse_id)
    songs = (artist.get("songs") or {}).get("results") or []
    return artist.get("name") or "", shapes.tracks(songs)


def _playlist_page(client: Any, playlist_id: str, limit: int | None) -> JsonDict:
    """get_playlist, also for the podcast pages it raises KeyError on."""
    bare = playlist_id.removeprefix("VL")
    if shapes.is_podcast(bare):
        page = client.get_podcast(bare, limit=limit)
    elif bare == NEW_EPISODES:
        page = client.get_episodes_playlist(bare)
    else:
        return dict(client.get_playlist(playlist_id, limit=limit))
    return {**page, "tracks": page.get("episodes") or []}


def _playlist(client: Any, browse_id: str) -> tuple[str, list[JsonDict]]:
    result = _playlist_page(client, browse_id, None)
    return result.get("title") or "", shapes.tracks(result.get("tracks") or [])


def _podcast(client: Any, browse_id: str) -> tuple[str, list[JsonDict]]:
    result = client.get_podcast(browse_id)
    return result.get("title") or "", shapes.tracks(result.get("episodes") or [])


BROWSERS = {"album": _album, "artist": _artist, "playlist": _playlist, "podcast": _podcast}


def browse(core: Core, params: p.Params) -> JsonDict:
    """Open a Collection: album/artist/playlist tracks, episodes, a YouTube playlist."""
    browse_id = p.req_str(params, "browse_id")
    kind = p.choice(params, "kind", (*BROWSERS, "yt_playlist"))
    if kind == "yt_playlist":  # all of YouTube: yt-dlp, no YouTube Music client
        title, items = youtube.browse_playlist(core, browse_id)
    else:
        title, items = BROWSERS[kind](core.client(), browse_id)
    return {"title": title, "items": items}


def home(core: Core, _params: p.Params) -> JsonDict:
    """Home feed rows."""
    rows = core.client().get_home(limit=HOME_ROWS)
    return {"sections": [shapes.section(r) for r in rows]}


def liked_songs(core: Core, params: p.Params) -> JsonDict:
    """List the "Liked music" playlist."""
    limit = p.opt_int(params, "limit", 100)
    with _sign_in_page_is_logged_out():
        result = _authed(core).get_liked_songs(limit=limit)
    # Everything here is liked by definition; the API often omits likeStatus.
    items = shapes.tracks(result.get("tracks") or [])
    return {"items": [{**t, "liked": True} for t in items]}


def library_playlists(core: Core, _params: p.Params) -> JsonDict:
    """Every playlist in the user's library."""
    found = _authed(core).get_library_playlists(limit=None)
    shaped = (shapes.playlist(x) for x in found)
    return {"items": [x for x in shaped if x["id"]]}  # an id-less row cannot be opened


def playlist(core: Core, params: p.Params) -> JsonDict:
    """One playlist with its first `limit` tracks (set_video_id included for removal).

    Bounded: "Liked Music" (LM) alone can hold thousands of tracks, and an
    unbounded get_playlist pages through all of them (> 40 s on a phone).
    """
    limit = p.opt_int(params, "limit", PLAYLIST_LIMIT)
    playlist_id = p.req_str(params, "id")
    with _sign_in_page_is_logged_out():
        result = _playlist_page(core.client(), playlist_id, limit)
    header = shapes.playlist(result)
    return {
        "playlist": {**header, "id": header["id"] or playlist_id},
        "items": shapes.tracks(result.get("tracks") or []),
    }


def rate_song(core: Core, params: p.Params) -> JsonDict:
    """Like / dislike / clear rating."""
    video_id = p.req_str(params, "video_id")
    rating = RATINGS[p.choice(params, "rating", RATINGS)]
    _authed(core).rate_song(video_id, rating)
    return {}


def create_playlist(core: Core, params: p.Params) -> JsonDict:
    """Create a playlist; returns its id."""
    title = p.req_str(params, "title")
    description = p.opt_str(params, "description", "") or ""
    privacy = p.choice(params, "privacy", PRIVACY, "PRIVATE")
    result = _authed(core).create_playlist(title, description=description, privacy_status=privacy)
    if not isinstance(result, str):
        msg = f"create_playlist returned no id: {result!r}"
        raise ExtractFailed(msg)
    return {"id": result}


def add_playlist_items(core: Core, params: p.Params) -> JsonDict:
    """Append videos to a playlist."""
    playlist_id = p.req_str(params, "playlist_id")
    video_ids = p.str_list(params, "video_ids")
    _check_status(_authed(core).add_playlist_items(playlist_id, video_ids), "add")
    return {}


def remove_playlist_items(core: Core, params: p.Params) -> JsonDict:
    """Remove videos; ytmusicapi needs setVideoId, so we resolve it from the playlist."""
    playlist_id = p.req_str(params, "playlist_id")
    wanted = set(p.str_list(params, "video_ids"))
    client = _authed(core)
    tracks = client.get_playlist(playlist_id, limit=None).get("tracks") or []
    items = [
        {"videoId": t["videoId"], "setVideoId": t["setVideoId"]}
        for t in tracks
        if t.get("videoId") in wanted and t.get("setVideoId")
    ]
    if not items:
        msg = f"none of {sorted(wanted)} are in {playlist_id}"
        raise NotFound(msg)
    _check_status(client.remove_playlist_items(playlist_id, items), "remove")
    return {}


def add_history_item(core: Core, params: p.Params) -> JsonDict:
    """Report a play to YouTube history (get_song -> playbackTracking -> ping).

    Some videos come back without a tracking URL; YouTube offers no way to
    record those plays, so they are skipped, not failed (ytmusicapi would
    raise KeyError there).
    """
    client = _authed(core)
    song = client.get_song(p.req_str(params, "video_id"))
    stats = (song.get("playbackTracking") or {}).get("videostatsPlaybackUrl") or {}
    if not stats.get("baseUrl"):
        return {}
    response = client.add_history_item(song)
    if not HTTP_OK_MIN <= response.status_code < HTTP_OK_MAX:
        msg = f"history ping returned HTTP {response.status_code}"
        raise NetworkError(msg)
    return {}
