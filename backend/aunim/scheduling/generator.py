"""Expand a schedule definition (RRULE + local start + IANA timezone) into UTC instants (ADR-001)."""

from __future__ import annotations

from datetime import UTC, datetime
from zoneinfo import ZoneInfo

from dateutil.rrule import rrulestr

MAX_INSTANCES = 2000


def parse_local(value: str, tz: str) -> datetime:
    """Parse 'YYYY-MM-DDTHH:MM' as wall time in `tz` (aware)."""
    naive = datetime.fromisoformat(value)
    return naive.replace(tzinfo=ZoneInfo(tz))


def expand(
    rrule: str | None,
    dtstart_local: str,
    tz: str,
    window_start_utc: datetime,
    window_end_utc: datetime,
    until_local: str | None = None,
) -> list[datetime]:
    """Return UTC instants in [window_start_utc, window_end_utc] for the schedule.

    Recurrence is evaluated in local wall time, so a daily 08:00 reminder stays at 08:00 across DST changes.
    """
    start = parse_local(dtstart_local, tz)
    until = parse_local(until_local, tz) if until_local else None
    if not rrule:
        instants = [start]
    else:
        body = rrule.removeprefix("RRULE:")
        rule = rrulestr(body, dtstart=start, ignoretz=False)
        lo = window_start_utc.astimezone(ZoneInfo(tz))
        hi = window_end_utc.astimezone(ZoneInfo(tz))
        instants = []
        for dt in rule.between(lo, hi, inc=True):
            # dateutil keeps the wall-clock fields; re-attach the zone so the offset is correct for that date.
            wall = dt.replace(tzinfo=ZoneInfo(tz))
            instants.append(wall)
            if len(instants) >= MAX_INSTANCES:
                break
    out: list[datetime] = []
    for local in instants:
        if until is not None and local > until:
            continue
        utc = local.astimezone(UTC)
        if window_start_utc <= utc <= window_end_utc:
            out.append(utc)
    return sorted(set(out))
