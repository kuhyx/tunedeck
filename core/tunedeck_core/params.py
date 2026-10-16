"""Parameter validation helpers: every bad input becomes BadParams, never a KeyError."""

from __future__ import annotations

from collections.abc import Collection, Mapping
from typing import Any

from tunedeck_core.errors import BadParams

Params = Mapping[str, Any]


def _bad(key: str, expected: str) -> BadParams:
    return BadParams(f"missing or invalid {key!r} (expected {expected})")


def req_str(params: Params, key: str) -> str:
    """Return a required non-empty string."""
    value = params.get(key)
    if not isinstance(value, str) or not value:
        raise _bad(key, "str")
    return value


def opt_str(params: Params, key: str, default: str | None = None) -> str | None:
    """Return an optional string (None/absent gives `default`)."""
    value = params.get(key)
    if value is None:
        return default
    if not isinstance(value, str):
        raise _bad(key, "str")
    return value


def choice(params: Params, key: str, allowed: Collection[str], default: str | None = None) -> str:
    """Return a string restricted to `allowed`; absent uses `default` if given."""
    value = params.get(key, default)
    if not isinstance(value, str) or value not in allowed:
        raise _bad(key, "one of " + "|".join(sorted(allowed)))
    return value


def opt_int(params: Params, key: str, default: int, minimum: int = 1) -> int:
    """Return an optional int >= minimum (bools rejected)."""
    value = params.get(key, default)
    if value is None:
        return default
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        raise _bad(key, f"int >= {minimum}")
    return value


def req_bool(params: Params, key: str) -> bool:
    """Return a required bool."""
    value = params.get(key)
    if not isinstance(value, bool):
        raise _bad(key, "bool")
    return value


def opt_bool(params: Params, key: str, *, default: bool = False) -> bool:
    """Return an optional bool."""
    value = params.get(key, default)
    if not isinstance(value, bool):
        raise _bad(key, "bool")
    return value


def str_list(params: Params, key: str, *, required: bool = True) -> list[str]:
    """Return a list of strings (non-empty when required)."""
    value = params.get(key, None if required else [])
    if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
        raise _bad(key, "list[str]")
    if required and not value:
        raise _bad(key, "non-empty list[str]")
    return list(value)


def str_map(params: Params, key: str) -> dict[str, str]:
    """Return an optional {str: str} mapping (absent gives {})."""
    value = params.get(key) or {}
    if not isinstance(value, dict) or not all(
        isinstance(k, str) and isinstance(v, str) for k, v in value.items()
    ):
        raise _bad(key, "dict[str, str]")
    return dict(value)


def req_map(params: Params, key: str) -> dict[str, Any]:
    """Return a required JSON object parameter."""
    value = params.get(key)
    if not isinstance(value, dict):
        raise _bad(key, "object")
    return dict(value)


def opt_map(params: Params, key: str) -> dict[str, Any]:
    """Return an optional JSON object parameter (absent/null gives {})."""
    if params.get(key) is None:
        return {}
    return req_map(params, key)
