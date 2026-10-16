"""Podcast feeds (feedparser on bytes we fetched) and iTunes Search API lookup."""

from __future__ import annotations

import calendar
import json
from collections.abc import Callable, Mapping
from datetime import UTC, datetime
from typing import Any

import feedparser

from tunedeck_core.errors import BadParams, NetworkError
from tunedeck_core.timefmt import parse_duration

ITUNES_SEARCH = "https://itunes.apple.com/search"
HttpGet = Callable[[str, Mapping[str, str] | None], bytes]
JsonDict = dict[str, Any]


def _iso(parsed: Any) -> str | None:
    if not parsed:
        return None
    when = datetime.fromtimestamp(calendar.timegm(parsed), tz=UTC)
    return when.isoformat().replace("+00:00", "Z")


def _enclosure(entry: Mapping[str, Any]) -> Mapping[str, Any] | None:
    for link in entry.get("enclosures") or []:
        if link.get("href"):
            return dict(link)
    return None


def _episode(entry: Mapping[str, Any], feed_url: str) -> JsonDict | None:
    enclosure = _enclosure(entry)
    if enclosure is None:
        return None
    audio_url = str(enclosure["href"])
    return {
        "guid": entry.get("id") or audio_url,
        "feed_url": feed_url,
        "title": entry.get("title") or "",
        "published": _iso(entry.get("published_parsed")),
        "duration_s": parse_duration(entry.get("itunes_duration")),
        "audio_url": audio_url,
        "mime": enclosure.get("type") or None,
    }


def _artwork(channel: Mapping[str, Any]) -> str | None:
    image = channel.get("image") or {}
    href = image.get("href") or image.get("url")
    return str(href) if href else None


def parse_feed(content: bytes, feed_url: str) -> tuple[JsonDict, list[JsonDict]]:
    """Return (Feed, [Episode]) for raw feed bytes; episodes without audio are dropped."""
    parsed = feedparser.parse(content)
    channel = parsed.get("feed") or {}
    if not parsed.get("version") and not parsed.get("entries"):
        msg = f"{feed_url} is not a feed"
        raise BadParams(msg)
    feed = {
        "url": feed_url,
        "title": channel.get("title") or feed_url,
        "author": channel.get("author") or channel.get("itunes_author") or None,
        "artwork": _artwork(channel),
    }
    episodes = [e for e in (_episode(x, feed_url) for x in parsed.get("entries", [])) if e]
    return feed, episodes


def fetch_feed(http_get: HttpGet, feed_url: str) -> tuple[JsonDict, list[JsonDict]]:
    """Fetch with our transport (certifi), then parse; never lets feedparser fetch."""
    return parse_feed(http_get(feed_url, None), feed_url)


def _podcast(result: Mapping[str, Any]) -> JsonDict:
    return {
        "url": result["feedUrl"],
        "title": result.get("collectionName") or result.get("trackName") or "",
        "author": result.get("artistName"),
        "artwork": result.get("artworkUrl600") or result.get("artworkUrl100"),
    }


def search_podcasts(http_get: HttpGet, query: str, limit: int = 25) -> list[JsonDict]:
    """ITunes Search API (media=podcast) -> [Feed]; results without a feed are skipped."""
    body = http_get(ITUNES_SEARCH, {"media": "podcast", "term": query, "limit": str(limit)})
    try:
        results = json.loads(body)["results"]
    except (ValueError, KeyError, TypeError) as exc:
        msg = f"unexpected iTunes answer: {exc}"
        raise NetworkError(msg) from exc
    return [_podcast(r) for r in results if r.get("feedUrl")]
