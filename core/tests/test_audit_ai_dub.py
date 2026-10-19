"""audit_downloads on an AI dub: flagged only when the saved file is provably that dub."""

from __future__ import annotations

from typing import Any

from tests.conftest import World
from tests.test_audiotrack import AI_DUB_EN
from tests.test_audit_downloads import FIELDS, Lib, _counts, _f
from tests.test_innertube import _answer
from tests.test_innertube_audiotrack import AI_ONLY as TUBE_AI_ONLY
from tunedeck_core.innertube import PLAYER_URL


def _dub_only(size: int) -> list[dict[str, Any]]:
    return [_f("140-0", AI_DUB_EN, size, language="en-US", language_preference=5)]


def test_only_an_ai_dub_left_is_flagged_when_the_file_is_that_dub(world: World) -> None:
    lib = Lib(world, [])
    lib.formats = _dub_only(lib.served)
    world.http.post_routes[PLAYER_URL] = _answer(streamingData=TUBE_AI_ONLY)
    assert lib.run() == _counts(flagged=1)
    assert lib.downloads() == 0
    entry = lib.entry()
    assert (entry["acont"], entry["ai_dub"], entry["filesize"]) == ("dubbed-auto", True, lib.served)
    (event,) = [r for r in world.latency if r["event"] == "audio_track"]
    assert (event["path"], event["ai_dub"]) == ("audit", True)
    assert lib.outcomes() == ["flagged"]


def test_an_ai_dub_of_another_size_is_unknown_and_untouched(world: World) -> None:
    lib = Lib(world, _dub_only(4444))  # the saved file is not provably this dub
    world.http.post_routes[PLAYER_URL] = _answer(streamingData=TUBE_AI_ONLY)
    assert lib.run() == _counts()
    assert (lib.downloads(), lib.song.read_bytes()) == (0, lib.before)
    assert not set(FIELDS) & set(lib.entry())
    assert [r for r in world.latency if r["event"] == "audio_track"] == []
    assert lib.outcomes() == ["unknown"]
