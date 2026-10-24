"""YouTube's search `sp=` parameter: a base64 protobuf of sort order + filters.

Layout (SearchParams): field 1 = sort, field 2 = Filters {1: upload date,
2: type, 3: duration}, field 30 = 1. With no sort and no filter this is
exactly yt-dlp's `YoutubeSearchIE._SEARCH_PARAMS` ("EgIQAfABAQ==", what
`ytsearchN:` sends), so the default videos search is unchanged. yt-dlp's test
URL `sp=EgQIBBgB` (upload date + duration) pins the filter field numbers; the
value codes below are YouTube's filter menu order.
"""

from __future__ import annotations

import base64

SORTS = {"relevance": 0, "upload_date": 2, "view_count": 3}
UPLOADED = {"hour": 1, "today": 2, "week": 3, "month": 4, "year": 5}
DURATIONS = {"short": 1, "long": 2, "medium": 3}  # short < 4 min, medium 4-20, long > 20
_TYPE_VIDEO = 1


_ONE_BYTE = 0x80


def _varint(field: int, value: int) -> bytes:
    # Every value here is < 128; only tag 30 needs two bytes (0xf0 0x01).
    tag = field << 3
    head = bytes([tag]) if tag < _ONE_BYTE else bytes([(tag & 0x7F) | _ONE_BYTE, tag >> 7])
    return head + bytes([value])


def encode(
    sort: str = "relevance", uploaded: str | None = None, duration: str | None = None
) -> str:
    """Base64 `sp` for a videos search (not URL-quoted); keys are validated by the caller."""
    filters = b""
    if uploaded is not None:
        filters += _varint(1, UPLOADED[uploaded])
    filters += _varint(2, _TYPE_VIDEO)
    if duration is not None:
        filters += _varint(3, DURATIONS[duration])
    raw = _varint(1, SORTS[sort]) if SORTS[sort] else b""
    raw += bytes([2 << 3 | 2, len(filters)]) + filters + _varint(30, 1)
    return base64.b64encode(raw).decode()
