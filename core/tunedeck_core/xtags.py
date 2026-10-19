"""YouTube format `xtags`: the audio-content tags (`acont`, `lang`, `drc`) of one format.

Two encodings carry the same key/value pairs:

- the googlevideo URL: query `xtags=acont%3Doriginal%3Alang%3Dde-DE` (HLS
  playlist URLs put it in the path, `/xtags/<value>/`), i.e. colon-separated
  `k=v` pairs;
- the raw InnerTube format object: field `xtags`, url-safe base64 (padding
  stripped) of a protobuf `{repeated XTag xtags = 1; XTag {string key = 1;
  string value = 2}}` (LuanRT/YouTube.js src/parser/classes/misc/Format.ts).

Both parsers never raise: anything malformed reads as "no tags".
"""

from __future__ import annotations

import base64
import binascii
from collections.abc import Iterator
from urllib.parse import parse_qs, unquote, urlparse

_LEN = 2  # protobuf wire type: length-delimited
_FIXED = {1: 8, 5: 4}  # wire type -> payload bytes (64-/32-bit)


def _pairs(text: str) -> dict[str, str]:
    """`acont=original:lang=de-DE` (or `&`-separated) -> dict; junk pairs are skipped."""
    tags: dict[str, str] = {}
    for part in text.replace("&", ":").split(":"):
        key, sep, value = part.partition("=")
        if sep and key:
            tags[key] = value
    return tags


def url_tags(url: str) -> dict[str, str]:
    """Tags from a googlevideo URL (query `xtags=` or path `/xtags/<v>/`)."""
    parsed = urlparse(url)
    tags: dict[str, str] = {}
    for raw in parse_qs(parsed.query).get("xtags", []):
        tags |= _pairs(raw)
    segments = parsed.path.split("/")
    for i, segment in enumerate(segments[:-1]):
        if segment == "xtags":
            tags |= _pairs(unquote(segments[i + 1]))
    return tags


def _varint(buf: bytes, pos: int) -> tuple[int, int]:
    value, shift = 0, 0
    while True:
        byte = buf[pos]  # IndexError on truncation: caller treats as garbage
        pos += 1
        value |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return value, pos
        shift += 7


def _fields(buf: bytes) -> Iterator[tuple[int, bytes]]:
    """(field number, payload) of every length-delimited field; other types skipped."""
    pos = 0
    while pos < len(buf):
        key, pos = _varint(buf, pos)
        wire = key & 7
        if wire == 0:
            _, pos = _varint(buf, pos)
        elif wire == _LEN:
            size, pos = _varint(buf, pos)
            if pos + size > len(buf):
                raise IndexError(pos)
            yield key >> 3, buf[pos : pos + size]
            pos += size
        elif wire in _FIXED:
            pos += _FIXED[wire]
        else:
            raise ValueError(wire)
    if pos != len(buf):
        raise IndexError(pos)


def proto_tags(raw: str) -> dict[str, str]:
    """Tags from the InnerTube `xtags` field (url-safe base64 protobuf)."""
    try:
        buf = base64.urlsafe_b64decode(raw + "=" * (-len(raw) % 4))
        tags: dict[str, str] = {}
        for number, entry in _fields(buf):
            if number != 1:
                continue
            kv = dict(_fields(entry))
            if 1 in kv:
                tags[kv[1].decode()] = kv.get(2, b"").decode()
    except binascii.Error, ValueError, IndexError:  # UnicodeDecodeError is a ValueError
        return {}
    return tags
