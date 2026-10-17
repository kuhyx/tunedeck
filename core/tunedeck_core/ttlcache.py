"""A small thread-safe in-memory cache with a time-to-live and an entry cap."""

from __future__ import annotations

import threading
import time
from collections import OrderedDict
from collections.abc import Callable


class TtlCache[V]:
    """Remember loaded values for `ttl_s` seconds; the oldest entry goes first when full.

    Loads run outside the lock: two racing misses may both fetch, which is
    cheaper than serialising every slow network read behind one lock.
    """

    def __init__(
        self, ttl_s: float, max_entries: int = 16, clock: Callable[[], float] | None = None
    ) -> None:
        """`clock` defaults to time.monotonic (tests pass a fake)."""
        self._ttl_s = ttl_s
        self._max = max_entries
        self._clock = clock or time.monotonic
        self._lock = threading.Lock()
        self._entries: OrderedDict[str, tuple[float, V]] = OrderedDict()

    def get_or_load(self, key: str, load: Callable[[], V]) -> V:
        """Return the cached value for `key`, calling `load` when absent or stale."""
        now = self._clock()
        with self._lock:
            hit = self._entries.get(key)
            if hit is not None and now - hit[0] < self._ttl_s:
                return hit[1]
        value = load()
        with self._lock:
            self._entries.pop(key, None)
            self._entries[key] = (now, value)
            while len(self._entries) > self._max:
                self._entries.popitem(last=False)
        return value
