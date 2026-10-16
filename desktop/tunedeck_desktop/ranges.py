"""HTTP Range parsing: the single byte-range subset media elements send."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class ByteRange:
    """An inclusive byte range [start, end] within a file."""

    start: int
    end: int

    @property
    def length(self) -> int:
        """Number of bytes in the range."""
        return self.end - self.start + 1


class UnsatisfiableRangeError(ValueError):
    """The range is well-formed but lies outside the file (HTTP 416)."""


def _number(text: str) -> int | None:
    """Parse an ASCII digit string; anything else (signs, '²') is None."""
    return int(text) if text.isascii() and text.isdigit() else None


def parse_range(header: str | None, size: int) -> ByteRange | None:
    """Parse a Range header against a file of `size` bytes.

    Returns None when the whole file should be sent: no header, a malformed
    one, or a multi-range request (RFC 9110 lets a server ignore those).
    Raises UnsatisfiableRangeError for a valid range that cannot be served.
    """
    if not header:
        return None
    unit, _, spec = header.partition("=")
    if unit.strip().lower() != "bytes" or "," in spec:
        return None
    first_text, sep, last_text = spec.strip().partition("-")
    if not sep:
        return None
    first, last = _number(first_text), _number(last_text)
    if not first_text:
        return None if last is None else _suffix(header, last, size)
    if first is None or (last_text and last is None):
        return None
    if first >= size:
        raise UnsatisfiableRangeError(header)
    end = size - 1 if last is None else min(last, size - 1)
    return None if end < first else ByteRange(first, end)


def _suffix(header: str, count: int, size: int) -> ByteRange:
    """Resolve the suffix form "bytes=-N": the last N bytes of the file."""
    if count == 0 or size == 0:
        raise UnsatisfiableRangeError(header)
    return ByteRange(max(size - count, 0), size - 1)
