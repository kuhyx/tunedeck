"""Duration parsing shared by RSS (itunes:duration) and ytmusicapi ("3:05")."""

from __future__ import annotations

import re

MAX_CLOCK_PARTS = 3
_SPOKEN_UNIT = {"hr": 3600, "hour": 3600, "h": 3600, "min": 60, "m": 60, "sec": 1, "s": 1}
_SPOKEN = re.compile(r"(\d+)\s*(hours?|hrs?|h|mins?|m|secs?|s)\b", re.IGNORECASE)


def format_clock(seconds: int) -> str:
    """Render seconds as H:MM:SS (or M:SS under an hour)."""
    hours, rest = divmod(seconds, 3600)
    minutes, secs = divmod(rest, 60)
    if hours:
        return f"{hours}:{minutes:02d}:{secs:02d}"
    return f"{minutes}:{secs:02d}"


def _number(raw: object) -> float | None:
    """Non-negative number from an int/float/str, else None (bools are not numbers)."""
    if isinstance(raw, bool) or not isinstance(raw, int | float | str):
        return None
    try:
        value = float(raw)
    except ValueError:
        return None
    return value if value >= 0 else None


def parse_duration(raw: object) -> int | None:
    """Parse "SS", "SS.f", "M:SS" or "H:MM:SS" (or a number) into whole seconds."""
    parts = raw.strip().split(":") if isinstance(raw, str) else [raw]
    if not 0 < len(parts) <= MAX_CLOCK_PARTS:
        return None
    numbers = [_number(part) for part in parts]
    total = 0.0
    for n in numbers:
        if n is None:
            return None
        total = total * 60 + n
    return int(total)


def parse_spoken(raw: object) -> int | None:
    """Parse YouTube Music podcast lengths like "25 min" or "1 hr 3 min"."""
    if not isinstance(raw, str):
        return None
    matches = _SPOKEN.findall(raw)
    if not matches:
        return None
    return sum(int(n) * _SPOKEN_UNIT[unit.lower().rstrip("s") or "s"] for n, unit in matches)
