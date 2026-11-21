"""Original title, last resort: yt-dlp asked in the video's own language."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

import pytest

from tests.conftest import FakeYtdlpError, World
from tests.test_original_title import _play, _title_events
from tests.test_original_title_fallback import (
    NOHL,
    _embedding_disabled,
)
from tunedeck_core import api, oembed, original_title
from tunedeck_core.errors import NetworkError

# --- yt-dlp asked in the video's own language: after /player without hl ---


def _ytdlp_original(lang: str | None, *, preference: int = 10) -> Callable[..., dict[str, Any]]:
    """Fake yt-dlp: hl=en answers the translation; `lang=<original>` answers the original."""

    def extract(ydl: Any, _url: str, _download: bool) -> dict[str, Any]:
        asked = ((ydl.params.get("extractor_args") or {}).get("youtube") or {}).get("lang")
        if asked == [lang]:
            return {"title": "Ein Lied", "uploader": "Kanal"}
        audio = {"acodec": "mp4a.40.2", "language": lang, "language_preference": preference}
        return {"title": "A Song", "uploader": "Channel", "formats": [{"acodec": "none"}, audio]}

    return extract


def _ytdlp_fails(_y: Any, _u: str, _d: bool) -> dict[str, Any]:
    raise FakeYtdlpError("HTTP Error 403")


def _lang_args(world: World) -> list[Any]:
    return [i.params.get("extractor_args", {}).get("youtube") for i in world.ydl.instances]


@pytest.mark.title_fallback
def test_embedding_disabled_player_miss_gets_the_original_from_ytdlp_lang(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original("de")
    world.configure()
    assert _play(world)["title"] == "Ein Lied"
    (event,) = _title_events(world)
    assert (event["ok"], event["source"], event["title"]) == (True, "ytdlp_lang", "Ein Lied")
    assert "player_nohl" in event["oembed_error"]
    assert _lang_args(world) == [None, {"lang": ["de"]}]


@pytest.mark.title_fallback
def test_embedding_disabled_ytdlp_lang_is_cached_for_download_and_retag(world: World) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original("de", preference=5)  # default track, no "original"
    world.configure()
    assert api._core is not None
    for _ in range(2):
        assert original_title.lookup(api._core, "abc") == oembed.Original("Ein Lied", "Kanal")
    assert len(world.ydl.instances) == 2


@pytest.mark.title_fallback
@pytest.mark.parametrize("lang", ["en", "en-US"])
def test_embedding_disabled_english_original_needs_one_ytdlp_call(world: World, lang: str) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = _ytdlp_original(lang)
    world.configure()
    assert api._core is not None
    assert original_title.lookup(api._core, "abc") == oembed.Original("A Song", "Channel")
    assert _lang_args(world) == [None]


@pytest.mark.title_fallback
@pytest.mark.parametrize("extractor", [_ytdlp_original(None), _ytdlp_fails])
def test_embedding_disabled_ytdlp_lang_failing_keeps_the_extractor_title(
    world: World, extractor: Callable[..., dict[str, Any]]
) -> None:
    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = extractor
    world.configure()
    assert _play(world)["title"] == "Song"
    (event,) = _title_events(world)
    assert event["ok"] is False
    for source in ("oembed", "player_nohl", "ytdlp_lang"):
        assert source in event["error"]


@pytest.mark.title_fallback
def test_embedding_disabled_caption_language_and_empty_answer(world: World) -> None:
    """A language known only from captions still counts; an empty title is a failure."""

    def extract(ydl: Any, _u: str, _d: bool) -> dict[str, Any]:
        if ydl.params.get("extractor_args"):
            return {"title": " ", "uploader": "Kanal"}
        return {"title": "A Song", "formats": [{"acodec": "opus", "language": "pl"}]}

    _embedding_disabled(world, NetworkError("HTTP 500"))
    world.ydl.extractor = extract
    world.configure()
    assert api._core is not None
    assert original_title.lookup(api._core, "abc") is None
    assert _lang_args(world) == [None, {"lang": ["pl"]}]


@pytest.mark.title_fallback
def test_embedding_disabled_player_hit_never_asks_ytdlp(world: World) -> None:
    _embedding_disabled(world, NOHL)
    world.ydl.extractor = _ytdlp_original("de")
    world.configure()
    assert _play(world)["title"] == "Eigener Titel"
    assert world.ydl.instances == []
