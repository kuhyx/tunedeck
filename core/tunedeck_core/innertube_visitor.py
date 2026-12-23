"""The visitor id InnerTube requests are sent as, and when it is thrown away.

YouTube turns a visitor id away as a whole: `/player` still says OK, but every
stream URL it hands out answers HTTP 403. Only a new id helps.
"""

from __future__ import annotations

import threading
from collections.abc import Callable, Mapping
from typing import Any

RENEW_S = 60.0  # at most one new visitor per minute: each one is a bot-check risk


class Visitor:
    """The current visitor id (None = the next answer hands us one)."""

    def __init__(self, clock: Callable[[], float]) -> None:
        """Start without an id; `clock` spaces the renewals."""
        self.id: str | None = None
        self._clock = clock
        self._lock = threading.Lock()
        self._renew_after = 0.0

    def learn(self, asked_as: str | None, answer: Mapping[str, Any]) -> None:
        """Take the id from an `answer`, unless the one it was `asked_as` was replaced since."""
        learned = (answer.get("responseContext") or {}).get("visitorData")
        with self._lock:
            if isinstance(learned, str) and learned and self.id == asked_as:
                self.id = learned

    def replace(self, rejected: str | None) -> bool:
        """Drop the `rejected` id; False when it is too soon for a new one.

        Songs asked for together are turned away together: the first one drops
        the id, the others only have to ask again.
        """
        with self._lock:
            if self.id != rejected:
                return True
            if self._clock() < self._renew_after:
                return False
            self._renew_after = self._clock() + RENEW_S
            self.id = None
            return True
