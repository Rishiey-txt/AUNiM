"""Injectable clock. Domain code must never call datetime.now() directly (A7)."""

from __future__ import annotations

import threading
from datetime import UTC, datetime, timedelta
from typing import Protocol


class Clock(Protocol):
    def now(self) -> datetime: ...


class SystemClock:
    def now(self) -> datetime:
        return datetime.now(UTC)


class FakeClock:
    """Controllable clock for tests. Callbacks registered with `call_at` run deterministically on advance."""

    def __init__(self, start: datetime) -> None:
        if start.tzinfo is None:
            raise ValueError("FakeClock requires an aware datetime")
        self._now = start.astimezone(UTC)
        self._lock = threading.Lock()
        self._callbacks: list[tuple[datetime, int, object]] = []
        self._seq = 0

    def now(self) -> datetime:
        return self._now

    def call_at(self, when: datetime, fn: object) -> None:
        self._seq += 1
        self._callbacks.append((when.astimezone(UTC), self._seq, fn))
        self._callbacks.sort(key=lambda c: (c[0], c[1]))

    def advance(self, delta: timedelta) -> None:
        target = self._now + delta
        while self._callbacks and self._callbacks[0][0] <= target:
            when, _, fn = self._callbacks.pop(0)
            self._now = when
            fn()  # type: ignore[operator]
        self._now = target

    def set(self, when: datetime) -> None:
        self.advance(when.astimezone(UTC) - self._now)


_clock: Clock = SystemClock()


def get_clock() -> Clock:
    return _clock


def set_clock(clock: Clock) -> None:
    global _clock
    _clock = clock


def utcnow() -> datetime:
    return _clock.now()


def ensure_utc(dt: datetime) -> datetime:
    return dt.replace(tzinfo=UTC) if dt.tzinfo is None else dt.astimezone(UTC)


def minutes(n: int) -> timedelta:
    return timedelta(minutes=n)
