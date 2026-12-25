"""Pure occurrence-state reducer (D3.3).

State is a deterministic function of the set of reminder events: events are ordered by (occurred_at_utc, event_id),
so any permutation of the same set yields the same state. `acknowledged` never becomes `reported_taken` without an
explicit `report_taken` event (INV-03). `missed` is device evidence; `unknown` is the server's "no evidence" verdict.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import datetime

DEVICE_EVENTS = frozenset(
    {"fired", "fired_late", "acknowledged", "snoozed", "report_taken", "report_not_taken", "completed", "missed"}
)
SERVER_EVENTS = frozenset({"server_unknown", "server_cancelled", "server_reinstated"})
ALL_EVENTS = DEVICE_EVENTS | SERVER_EVENTS
TERMINAL = frozenset({"reported_taken", "reported_not_taken", "completed", "missed", "cancelled"})
ACTIVE = frozenset({"triggered", "snoozed"})


@dataclass(frozen=True)
class Event:
    type: str
    occurred_at_utc: datetime
    event_id: str
    received_at: datetime | None = None


@dataclass(frozen=True)
class State:
    status: str
    late: bool = False
    fired_late: bool = False
    snooze_count: int = 0
    last_event_at: datetime | None = None
    reason: str | None = None


def _step(status: str, kind: str, ev: str) -> str:
    """One transition. Unknown/illegal transitions leave the status unchanged."""
    medication = kind == "medication"
    if status == "scheduled":
        return {
            "fired": "triggered",
            "fired_late": "triggered",
            "acknowledged": "acknowledged",
            "snoozed": "snoozed",
            "missed": "missed",
            "report_taken": "reported_taken" if medication else status,
            "report_not_taken": "reported_not_taken" if medication else status,
            "completed": "completed" if not medication else status,
            "server_unknown": "unknown",
            "server_cancelled": "cancelled",
        }.get(ev, status)
    if status in ("triggered", "snoozed"):
        return {
            "fired": "triggered",
            "fired_late": "triggered",
            "acknowledged": "acknowledged",
            "snoozed": "snoozed",
            "missed": "missed",
            "report_taken": "reported_taken" if medication else status,
            "report_not_taken": "reported_not_taken" if medication else status,
            "completed": "completed" if not medication else status,
        }.get(ev, status)
    if status == "acknowledged":
        return {
            "report_taken": "reported_taken" if medication else status,
            "report_not_taken": "reported_not_taken" if medication else status,
            "completed": "completed" if not medication else status,
        }.get(ev, status)
    if status == "unknown":
        # Late device evidence amends the server verdict (D2.3); treat as if the occurrence had been scheduled.
        if ev in DEVICE_EVENTS:
            return _step("scheduled", kind, ev)
        return status
    if status == "cancelled" and ev == "server_reinstated":
        return "scheduled"
    return status


def reduce_events(kind: str, events: Iterable[Event]) -> State:
    ordered = sorted(events, key=lambda e: (e.occurred_at_utc, e.event_id))
    status = "scheduled"
    late = fired_late = False
    snoozes = 0
    last: datetime | None = None
    unknown_at: datetime | None = None
    reason: str | None = None
    for e in ordered:
        if e.type not in ALL_EVENTS:
            continue
        before = status
        status = _step(status, kind, e.type)
        if e.type == "server_unknown":
            unknown_at = e.occurred_at_utc
        if status != before or e.type in DEVICE_EVENTS:
            last = e.occurred_at_utc
        if e.type == "snoozed" and status == "snoozed" and before != "snoozed":
            snoozes += 1
        if e.type == "fired_late" and status == "triggered":
            fired_late = True
        if before == "unknown" and status != "unknown":
            late = True
        if status == "cancelled":
            reason = "schedule_changed"
    # Device evidence that reached the server after it had already concluded `unknown` is flagged late, even if the
    # evidence itself (by device clock) happened earlier and so sorted before the server verdict.
    if unknown_at is not None:
        for e in ordered:
            if e.type in DEVICE_EVENTS and e.received_at is not None and e.received_at > unknown_at:
                late = True
                break
    return State(status=status, late=late, fired_late=fired_late, snooze_count=snoozes, last_event_at=last, reason=reason)
