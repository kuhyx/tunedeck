"""Unit tests: range parsing, path resolution, content types, copying."""

from __future__ import annotations

import io
from pathlib import Path

import pytest

from tunedeck_desktop.files import content_type, copy_range, resolve_under
from tunedeck_desktop.ranges import ByteRange, UnsatisfiableRangeError, parse_range


@pytest.mark.parametrize(
    ("header", "expected"),
    [
        (None, None),
        ("", None),
        ("bytes=0-0", ByteRange(0, 0)),
        ("bytes=0-", ByteRange(0, 99)),
        ("bytes=10-2000", ByteRange(10, 99)),
        ("bytes=-10", ByteRange(90, 99)),
        ("bytes=-500", ByteRange(0, 99)),
        ("BYTES = 5-6", ByteRange(5, 6)),
        ("items=0-5", None),
        ("bytes=0-1,5-6", None),
        ("bytes=5", None),
        ("bytes=-", None),
        ("bytes=a-5", None),
        ("bytes=5-b", None),
        ("bytes=+5-6", None),
        ("bytes=9-3", None),
        ("bytes=²-3", None),
    ],
)
def test_parse_range(header: str | None, expected: ByteRange | None) -> None:
    assert parse_range(header, 100) == expected


@pytest.mark.parametrize(
    ("header", "size"), [("bytes=100-", 100), ("bytes=-0", 100), ("bytes=-5", 0)]
)
def test_unsatisfiable(header: str, size: int) -> None:
    with pytest.raises(UnsatisfiableRangeError):
        parse_range(header, size)


def test_byte_range_length() -> None:
    assert ByteRange(10, 19).length == 10


def test_resolve_under(tmp_path: Path) -> None:
    (tmp_path / "a").mkdir()
    (tmp_path / "a" / "f.txt").write_text("x")
    assert resolve_under(tmp_path, "a/f.txt") == (tmp_path / "a" / "f.txt").resolve()
    assert resolve_under(tmp_path, "a") is None
    assert resolve_under(tmp_path, "../x") is None
    assert resolve_under(tmp_path, "a/f.txt\x00") is None
    assert resolve_under(tmp_path / "missing-root", "f.txt") is None


def test_resolve_under_symlink_loop(tmp_path: Path) -> None:
    (tmp_path / "loop").symlink_to(tmp_path / "loop")
    assert resolve_under(tmp_path, "loop") is None


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("x.wasm", "application/wasm"),
        ("x.M4A", "audio/mp4"),
        ("x.opus", "audio/ogg"),
        ("x.js", "text/javascript"),
        ("x.png", "image/png"),
        ("x.unknownext", "application/octet-stream"),
    ],
)
def test_content_type(name: str, expected: str) -> None:
    assert content_type(Path(name)) == expected


def test_copy_range_copies_exact_length() -> None:
    dst = io.BytesIO()
    copy_range(io.BytesIO(b"abcdefgh"), dst, 5, chunk=2)
    assert dst.getvalue() == b"abcde"


def test_copy_range_stops_at_eof() -> None:
    dst = io.BytesIO()
    copy_range(io.BytesIO(b"abc"), dst, 10)
    assert dst.getvalue() == b"abc"


class _HangUp(io.BytesIO):
    def write(self, _data: object, /) -> int:
        raise BrokenPipeError


def test_copy_range_swallows_client_disconnect() -> None:
    copy_range(io.BytesIO(b"abc"), _HangUp(), 3)
