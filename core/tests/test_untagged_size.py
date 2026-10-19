"""tagging.untagged_size: a tagged download's byte size as YouTube served it."""

from __future__ import annotations

import shutil
import struct
from pathlib import Path

from tests.conftest import FIXTURES
from tunedeck_core import tagging

TAGS = tagging.Tags("Ein Lied", "Kanal", "Album", b"\xff\xd8\xff" + b"j" * 900)


def atom(kind: bytes, payload: bytes) -> bytes:
    return struct.pack(">I4s", 8 + len(payload), kind) + payload


def _atoms(data: bytes) -> list[tuple[bytes, bytes]]:
    out, off = [], 0
    while off < len(data):
        size, kind = struct.unpack(">I4s", data[off : off + 8])
        out.append((kind, data[off + 8 : off + size]))
        off += size
    return out


def bare_m4a(dest: Path, extra_udta: bytes = b"") -> int:
    """silence.m4a without its ffmpeg udta (like a YouTube DASH file); returns its size.

    `extra_udta` keeps a udta holding only that child (a pre-existing non-tag box).
    The fixture's mdat precedes moov, so no chunk offset moves.
    """
    out = b""
    for kind, payload in _atoms((FIXTURES / "silence.m4a").read_bytes()):
        body = payload
        if kind == b"moov":
            kids = [atom(k, p) for k, p in _atoms(payload) if k != b"udta"]
            if extra_udta:
                kids.append(atom(b"udta", extra_udta))
            body = b"".join(kids)
        out += atom(kind, body)
    dest.write_bytes(out)
    return len(out)


def test_new_tags_round_trip_to_the_served_size(tmp_path: Path) -> None:
    song = tmp_path / "a.m4a"
    served = bare_m4a(song)
    tagging.tag_m4a(song, TAGS)
    assert song.stat().st_size > served
    assert tagging.untagged_size(song) == served
    tagging.retitle_m4a(song, "Another, much longer original title than before")
    assert tagging.untagged_size(song) == served


def test_a_udta_with_other_boxes_loses_only_its_meta(tmp_path: Path) -> None:
    song = tmp_path / "a.m4a"
    served = bare_m4a(song, extra_udta=atom(b"XYZ ", b"keep"))
    tagging.tag_m4a(song, TAGS)
    assert tagging.untagged_size(song) == served


def test_an_untagged_file_is_its_own_size(tmp_path: Path) -> None:
    song = tmp_path / "a.m4a"
    served = bare_m4a(song)
    assert tagging.untagged_size(song) == served
    served = bare_m4a(song, extra_udta=atom(b"XYZ ", b"keep"))  # a udta without tags
    assert tagging.untagged_size(song) == served


def test_unparseable_files_have_no_untagged_size(tmp_path: Path) -> None:
    junk = tmp_path / "junk.m4a"
    junk.write_bytes(b"\x00\x00\x00\x01ftyp" + b"\x00" * 12)  # 64-bit size: unsupported
    assert tagging.untagged_size(junk) is None
    junk.write_bytes(atom(b"ftyp", b"x"))  # no moov
    assert tagging.untagged_size(junk) is None
    junk.write_bytes(b"\x00\x00")  # truncated header
    assert tagging.untagged_size(junk) is None
    junk.write_bytes(atom(b"ftyp", b"x") + b"\x00\x00\x00\xffmoov")  # atom past EOF
    assert tagging.untagged_size(junk) is None
    assert tagging.untagged_size(tmp_path / "missing.m4a") is None
    copy = tmp_path / "ffmpeg.m4a"
    shutil.copy(FIXTURES / "silence.m4a", copy)  # ffmpeg's own udta/meta counts as tags
    assert tagging.untagged_size(copy) == copy.stat().st_size - 61
