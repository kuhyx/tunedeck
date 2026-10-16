"""Podcast subscriptions + per-feed episode cache as JSON in the host's state dir."""

from __future__ import annotations

import hashlib
from pathlib import Path
from typing import Any

from tunedeck_core.jsonfile import read_json, write_json

JsonDict = dict[str, Any]


class RssStore:
    """subscriptions.json (list of Feed) and feeds/<sha1(url)>.json episode caches."""

    def __init__(self, state_dir: Path) -> None:
        """Use `state_dir` (created lazily on first write)."""
        self._subs = state_dir / "subscriptions.json"
        self._feeds = state_dir / "feeds"

    def subscriptions(self) -> list[JsonDict]:
        """All subscribed feeds in subscription order."""
        data: list[JsonDict] = read_json(self._subs, [], list)
        return data

    def subscribe(self, feed: JsonDict) -> None:
        """Add or refresh a feed (keyed by url, position kept)."""
        subs = self.subscriptions()
        for i, existing in enumerate(subs):
            if existing.get("url") == feed["url"]:
                subs[i] = feed
                break
        else:
            subs.append(feed)
        write_json(self._subs, subs)

    def unsubscribe(self, feed_url: str) -> None:
        """Remove a feed and its cache; unknown urls are a no-op."""
        subs = [s for s in self.subscriptions() if s.get("url") != feed_url]
        write_json(self._subs, subs)
        self._cache(feed_url).unlink(missing_ok=True)

    def feed_title(self, feed_url: str) -> str | None:
        """Title of a subscribed feed, if any."""
        for sub in self.subscriptions():
            if sub.get("url") == feed_url:
                return str(sub.get("title") or "") or None
        return None

    def _cache(self, feed_url: str) -> Path:
        digest = hashlib.sha1(feed_url.encode()).hexdigest()  # noqa: S324 - a file name, not security
        return self._feeds / f"{digest}.json"

    def cached_episodes(self, feed_url: str) -> list[JsonDict] | None:
        """Last fetched episodes for `feed_url`, or None if never fetched."""
        data: list[JsonDict] | None = read_json(self._cache(feed_url), None, list)
        return data

    def save_episodes(self, feed_url: str, episodes: list[JsonDict]) -> None:
        """Replace the episode cache for `feed_url`."""
        write_json(self._cache(feed_url), episodes)
