"""Shared/exclusive lock guarding the imported yt-dlp zipapp.

Extractions, searches and downloads use yt-dlp concurrently (shared); an
update replaces the zipapp file in place and re-imports it (exclusive).
zipimport re-reads the archive by path with the offsets it cached, so an
extraction still running while the file is swapped would read garbage.
"""

from __future__ import annotations

import threading
from collections.abc import Iterator
from contextlib import contextmanager


class SharedExclusiveLock:
    """Many readers or one writer; a waiting writer blocks new readers."""

    def __init__(self) -> None:
        """Start unlocked."""
        self._cond = threading.Condition()
        self._readers = 0
        self._writing = False
        self._writers_waiting = 0

    @contextmanager
    def shared(self) -> Iterator[None]:
        """Hold the lock alongside other readers."""
        with self._cond:
            while self._writing or self._writers_waiting:
                self._cond.wait()
            self._readers += 1
        try:
            yield
        finally:
            with self._cond:
                self._readers -= 1
                self._cond.notify_all()

    @contextmanager
    def exclusive(self) -> Iterator[None]:
        """Hold the lock alone (waits for running readers to finish)."""
        with self._cond:
            self._writers_waiting += 1
            while self._writing or self._readers:
                self._cond.wait()
            self._writers_waiting -= 1
            self._writing = True
        try:
            yield
        finally:
            with self._cond:
                self._writing = False
                self._cond.notify_all()
