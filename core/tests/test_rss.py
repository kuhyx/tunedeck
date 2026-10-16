"""RSS parsing (round-trip property), iTunes search, durations, subscription store."""

from __future__ import annotations

import json
from datetime import UTC, datetime
from email.utils import format_datetime
from pathlib import Path
from xml.sax.saxutils import escape

import pytest
from hypothesis import given, settings
from hypothesis import strategies as st

from tests.conftest import FakeHttp
from tunedeck_core import rss, timefmt
from tunedeck_core.errors import BadParams, Internal, NetworkError
from tunedeck_core.rss_store import RssStore

FEED = "https://pod.example/feed.xml"

# XML-legal, no surrounding whitespace (feedparser strips it), no markup chars
# that feedparser would sanitise as HTML.
text = (
    st.text(
        st.characters(codec="utf-8", categories=["L", "N", "Zs"], exclude_characters="\x00"),
        min_size=1,
        max_size=30,
    )
    .map(str.strip)
    .filter(bool)
)


@st.composite
def episodes(draw: st.DrawFn) -> dict[str, object]:
    n = draw(st.integers(min_value=0, max_value=99999))
    seconds = draw(st.integers(min_value=0, max_value=3 * 86400))
    when = draw(
        st.datetimes(min_value=datetime(1990, 1, 1), max_value=datetime(2090, 1, 1))
    ).replace(microsecond=0, tzinfo=UTC)
    return {
        "guid": f"guid-{n}",
        "feed_url": FEED,
        "title": draw(text),
        "published": when.isoformat().replace("+00:00", "Z"),
        "duration_s": seconds,
        "audio_url": f"https://cdn.example/{n}.mp3",
        "mime": "audio/mpeg",
    }


def _item(ep: dict[str, object]) -> str:
    when = datetime.fromisoformat(str(ep["published"]).replace("Z", "+00:00"))
    return (
        f"<item><title>{escape(str(ep['title']))}</title><guid>{ep['guid']}</guid>"
        f"<pubDate>{format_datetime(when)}</pubDate>"
        f"<itunes:duration>{timefmt.format_clock(int(str(ep['duration_s'])))}</itunes:duration>"
        f'<enclosure url="{ep["audio_url"]}" type="{ep["mime"]}" length="1"/></item>'
    )


def _feed_xml(title: str, items: list[dict[str, object]]) -> bytes:
    body = "".join(_item(e) for e in items)
    return (
        '<?xml version="1.0" encoding="utf-8"?>'
        '<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">'
        f"<channel><title>{escape(title)}</title><itunes:author>Host</itunes:author>"
        f'<itunes:image href="https://img.example/a.jpg"/>{body}</channel></rss>'
    ).encode()


@settings(max_examples=60, deadline=None)
@given(text, st.lists(episodes(), max_size=5, unique_by=lambda e: e["guid"]))
def test_feed_round_trip(title: str, items: list[dict[str, object]]) -> None:
    feed, parsed = rss.parse_feed(_feed_xml(title, items), FEED)
    assert feed == {
        "url": FEED,
        "title": title,
        "author": "Host",
        "artwork": "https://img.example/a.jpg",
    }
    assert parsed == items


def test_entry_without_enclosure_skipped_and_fallbacks() -> None:
    xml = (
        b'<rss version="2.0"><channel><title>T</title><image><url>https://i/x.png</url></image>'
        b"<item><title>no audio</title></item>"
        b'<item><enclosure url="https://a/1.m4a"/></item></channel></rss>'
    )
    feed, eps = rss.parse_feed(xml, FEED)
    assert feed["artwork"] == "https://i/x.png"
    assert feed["author"] is None
    assert eps == [
        {
            "guid": "https://a/1.m4a",
            "feed_url": FEED,
            "title": "",
            "published": None,
            "duration_s": None,
            "audio_url": "https://a/1.m4a",
            "mime": None,
        }
    ]


def test_garbage_feed_raises() -> None:
    with pytest.raises(BadParams, match="not a feed"):
        rss.parse_feed(b"<html><body>nope", FEED)


@given(st.integers(min_value=0, max_value=10**7))
def test_clock_round_trip(seconds: int) -> None:
    assert timefmt.parse_duration(timefmt.format_clock(seconds)) == seconds


@pytest.mark.parametrize(
    ("raw", "want"),
    [
        ("90", 90),
        ("1:30", 90),
        ("1:00:01", 3601),
        ("12.7", 12),
        ("", None),
        (None, None),
        ("a:b", None),
        ("1:2:3:4", None),
        ("-5", None),
        (42, 42),
        (3.9, 3),
    ],
)
def test_parse_duration_examples(raw: object, want: int | None) -> None:
    assert timefmt.parse_duration(raw) == want


def test_itunes_search_maps_feeds() -> None:
    http = FakeHttp(
        routes={
            rss.ITUNES_SEARCH: json.dumps(
                {
                    "results": [
                        {
                            "feedUrl": "https://f/1",
                            "collectionName": "Pod",
                            "artistName": "A",
                            "artworkUrl600": "https://art/600",
                        },
                        {"collectionName": "no feed"},
                        {
                            "feedUrl": "https://f/2",
                            "trackName": "Alt",
                            "artworkUrl100": "https://art/100",
                        },
                    ]
                }
            ).encode()
        }
    )
    items = rss.search_podcasts(http.get, "linux", limit=7)
    assert http.requests == [
        (rss.ITUNES_SEARCH, {"media": "podcast", "term": "linux", "limit": "7"})
    ]
    assert items == [
        {"url": "https://f/1", "title": "Pod", "author": "A", "artwork": "https://art/600"},
        {"url": "https://f/2", "title": "Alt", "author": None, "artwork": "https://art/100"},
    ]


def test_itunes_bad_json_is_network_error() -> None:
    http = FakeHttp(routes={rss.ITUNES_SEARCH: b"<html>"})
    with pytest.raises(NetworkError, match="iTunes"):
        rss.search_podcasts(http.get, "x")


def test_store_subscribe_unsubscribe_and_cache(tmp_path: Path) -> None:
    store = RssStore(tmp_path / "state")
    assert store.subscriptions() == []
    feed = {"url": FEED, "title": "T", "author": None, "artwork": None}
    store.subscribe(feed)
    store.subscribe({**feed, "title": "T2"})
    assert store.subscriptions() == [{**feed, "title": "T2"}]
    assert store.cached_episodes(FEED) is None
    store.save_episodes(FEED, [{"guid": "g"}])
    assert store.cached_episodes(FEED) == [{"guid": "g"}]
    store.unsubscribe(FEED)
    store.unsubscribe(FEED)
    assert store.subscriptions() == []
    reopened = RssStore(tmp_path / "state")
    assert reopened.subscriptions() == []
    assert not list((tmp_path / "state").glob("*.tmp"))


def test_store_corrupt_file_is_internal(tmp_path: Path) -> None:
    (tmp_path / "subscriptions.json").write_text("{not json")
    with pytest.raises(Internal, match="corrupt"):
        RssStore(tmp_path).subscriptions()
    (tmp_path / "subscriptions.json").write_text('{"a": 1}')
    with pytest.raises(Internal, match="corrupt"):
        RssStore(tmp_path).subscriptions()


@pytest.mark.parametrize(
    ("raw", "want"),
    [
        ("25 min", 1500),
        ("25 mins", 1500),
        ("1 hr 3 min", 3780),
        ("2 hours", 7200),
        ("90 sec", 90),
        ("1h 2m 3s", 3723),
        ("soon", None),
        (None, None),
        (25, None),
    ],
)
def test_parse_spoken_examples(raw: object, want: int | None) -> None:
    assert timefmt.parse_spoken(raw) == want
