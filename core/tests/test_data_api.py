"""Data API v3 parser: the second original-title source."""

from __future__ import annotations

import json
from collections.abc import Mapping
from typing import Any

import pytest

from tunedeck_core import data_api
from tunedeck_core.oembed import Original, OriginalMissing


def _get(snippet: Any) -> Any:
    def get(_url: str, _params: Mapping[str, str] | None) -> bytes:
        return json.dumps({"items": [{"snippet": snippet}]}).encode()

    return get


@pytest.mark.parametrize(
    ("snippet", "author"),
    [
        ({"title": "T"}, None),
        ({"title": "T", "channelTitle": ""}, None),
        ({"title": "T", "channelTitle": 3}, None),
        ({"title": "T", "channelTitle": "C"}, "C"),
    ],
)
def test_fetch_author_is_optional(snippet: dict[str, Any], author: str | None) -> None:
    assert data_api.fetch(_get(snippet), "k", "abc") == Original("T", author)


@pytest.mark.parametrize("snippet", [{"title": " "}, {"title": 3}, "x", None])
def test_fetch_without_a_usable_title_is_missing(snippet: Any) -> None:
    with pytest.raises(OriginalMissing, match="data_api abc"):
        data_api.fetch(_get(snippet), "k", "abc")
