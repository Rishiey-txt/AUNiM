"""Scheduling service: schedule lifecycle, durable occurrence generation, versioned edits and event application."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from aunim.audit.service import record_change
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.ids import uuid7
from aunim.scheduling.generator import expand, parse_local
from aunim.scheduling.models import CalendarEvent, Medication, Occurrence, ReminderEvent, Routine, Schedule
from aunim.scheduling.reducer import Event, reduce_events


@dataclass
class ScheduleSpec:
    dtstart_local: str
    rrule: str | None = "FREQ=DAILY"
    until_local: str | None = None
    lead_times_min: list[int] = field(default_factory=lambda: [0])
    followup_window_min: int = 30
    grace_window_min: int = 60
    max_snoozes: int = 2
    snooze_min: int = 10
    escalate_on_unconfirmed: bool = False

    def comparable(self) -> tuple[Any, ...]:
        return (self.dtstart_local, self.rrule, self.until_local, tuple(self.lead_times_min), self.followup_window_min,
                self.grace_window_min, self.max_snoozes, self.snooze_min, self.escalate_on_unconfirmed)


def spec_of(s: Schedule) -> ScheduleSpec:
    return ScheduleSpec(s.dtstart_local, s.rrule, s.until_local, list(s.lead_times_min or [0]), s.followup_window_min,
                        s.grace_window_min, s.max_snoozes, s.snooze_min, s.escalate_on_unconfirmed)


def validate_spec(spec: ScheduleSpec, tz: str) -> None:
    parse_local(spec.dtstart_local, tz)
    if spec.until_local:
        parse_local(spec.until_local, tz)
    if spec.rrule:
        expand(spec.rrule, spec.dtstart_local, tz, utcnow(), utcnow() + timedelta(days=1), spec.until_local)
    if any(x < 0 or x > 24 * 60 for x in spec.lead_times_min):
        raise ValueError("lead times must be between 0 and 1440 minutes")


def create_schedule(db: Session, *, patient_id: str, tz: str, kind: str, spec: ScheduleSpec,
                    medication_id: str | None = None, routine_id: str | None = None,
                    calendar_event_id: str | None = None) -> Schedule:
    validate_spec(spec, tz)
    s = Schedule(patient_id=patient_id, kind=kind, medication_id=medication_id, routine_id=routine_id,
                 calendar_event_id=calendar_event_id, timezone=tz, version=1, rrule=spec.rrule,
                 dtstart_local=spec.dtstart_local, until_local=spec.until_local,
                 lead_times_min=sorted(set(spec.lead_times_min)) or [0], followup_window_min=spec.followup_window_min,
                 grace_window_min=spec.grace_window_min, max_snoozes=spec.max_snoozes, snooze_min=spec.snooze_min,
                 escalate_on_unconfirmed=spec.escalate_on_unconfirmed)
    db.add(s)
    db.flush()
    record_change(db, patient_id, "schedule", s.id)
    generate(db, s)
    return s


def _add_server_event(db: Session, occ: Occurrence, etype: str, at: datetime, reason: str | None = None) -> None:
    db.add(ReminderEvent(occurrence_id=occ.id, device_id=None, event_id=uuid7(), type=etype, occurred_at_utc=at,
                         payload={"reason": reason} if reason else {}))
    db.flush()
    apply_events(db, occ)


def generate(db: Session, s: Schedule, now: datetime | None = None) -> int:
    """Idempotently materialise occurrences for the rolling horizon. Unique (schedule_id, scheduled_for_utc)."""
    if s.paused_at is not None or s.ended_at is not None:
        return 0
    now = now or utcnow()
    horizon = now + timedelta(days=get_settings().horizon_days)
    instants = expand(s.rrule, s.dtstart_local, s.timezone, now - timedelta(minutes=1), horizon, s.until_local)
    existing = {o.scheduled_for_utc: o for o in db.scalars(
        select(Occurrence).where(Occurrence.schedule_id == s.id, Occurrence.scheduled_for_utc >= now - timedelta(minutes=1)))}
    created = 0
    for at in instants:
        occ = existing.get(at)
        if occ is None:
            occ = Occurrence(schedule_id=s.id, schedule_version=s.version, patient_id=s.patient_id, kind=s.kind,
                             scheduled_for_utc=at, status="scheduled")
            try:
                with db.begin_nested():
                    db.add(occ)
                    db.flush()
            except IntegrityError:
                continue  # another worker generated it first
            record_change(db, s.patient_id, "occurrence", occ.id)
            created += 1
        elif occ.status == "cancelled" and at > now:
            _add_server_event(db, occ, "server_reinstated", now)
            occ.schedule_version = s.version
    return created


def cancel_future(db: Session, s: Schedule, reason: str, keep: set[datetime] | None = None, now: datetime | None = None) -> int:
    now = now or utcnow()
    n = 0
    for occ in db.scalars(select(Occurrence).where(Occurrence.schedule_id == s.id, Occurrence.scheduled_for_utc > now,
                                                   Occurrence.status == "scheduled")):
        if keep is not None and occ.scheduled_for_utc in keep:
            occ.schedule_version = s.version
            record_change(db, s.patient_id, "occurrence", occ.id)
            continue
        _add_server_event(db, occ, "server_cancelled", now, reason)
        occ.status_reason = reason
        n += 1
    return n


def edit_schedule(db: Session, s: Schedule, spec: ScheduleSpec) -> Schedule:
    """Versioned edit: future `scheduled` occurrences that no longer match are cancelled, new ones generated.
    Past occurrences are never rewritten (T2.3)."""
    if spec.comparable() == spec_of(s).comparable():
        return s
    validate_spec(spec, s.timezone)
    now = utcnow()
    s.version += 1
    s.rrule, s.dtstart_local, s.until_local = spec.rrule, spec.dtstart_local, spec.until_local
    s.lead_times_min = sorted(set(spec.lead_times_min)) or [0]
    s.followup_window_min, s.grace_window_min = spec.followup_window_min, spec.grace_window_min
    s.max_snoozes, s.snooze_min, s.escalate_on_unconfirmed = spec.max_snoozes, spec.snooze_min, spec.escalate_on_unconfirmed
    keep = set(expand(s.rrule, s.dtstart_local, s.timezone, now, now + timedelta(days=get_settings().horizon_days),
                      s.until_local)) if s.paused_at is None and s.ended_at is None else set()
    cancel_future(db, s, "schedule_edited", keep=keep, now=now)
    record_change(db, s.patient_id, "schedule", s.id)
    generate(db, s, now)
    return s


def pause(db: Session, s: Schedule) -> None:
    if s.paused_at is None:
        s.paused_at = utcnow()
        cancel_future(db, s, "paused")
        record_change(db, s.patient_id, "schedule", s.id)


def resume(db: Session, s: Schedule) -> None:
    if s.paused_at is not None:
        s.paused_at = None
        record_change(db, s.patient_id, "schedule", s.id)
        generate(db, s)


def end(db: Session, s: Schedule, reason: str = "ended") -> None:
    if s.ended_at is None:
        s.ended_at = utcnow()
        cancel_future(db, s, reason)
        record_change(db, s.patient_id, "schedule", s.id)


def apply_events(db: Session, occ: Occurrence) -> Occurrence:
    rows = db.scalars(select(ReminderEvent).where(ReminderEvent.occurrence_id == occ.id)).all()
    state = reduce_events(occ.kind, [Event(r.type, r.occurred_at_utc, r.event_id, r.received_at) for r in rows])
    changed = (occ.status, occ.late, occ.fired_late) != (state.status, state.late, state.fired_late)
    occ.status, occ.late, occ.fired_late = state.status, state.late, state.fired_late
    occ.snooze_count, occ.last_event_at = state.snooze_count, state.last_event_at
    if changed:
        record_change(db, occ.patient_id, "occurrence", occ.id)
    return occ


def schedules_for(db: Session, *, medication_id: str | None = None, routine_id: str | None = None,
                  calendar_event_id: str | None = None, include_ended: bool = False) -> list[Schedule]:
    q = select(Schedule)
    if medication_id:
        q = q.where(Schedule.medication_id == medication_id)
    if routine_id:
        q = q.where(Schedule.routine_id == routine_id)
    if calendar_event_id:
        q = q.where(Schedule.calendar_event_id == calendar_event_id)
    if not include_ended:
        q = q.where(Schedule.ended_at.is_(None))
    return list(db.scalars(q.order_by(Schedule.dtstart_local)))


def serialize_schedule(s: Schedule) -> dict[str, Any]:
    return {
        "id": s.id, "kind": s.kind, "rrule": s.rrule, "dtstart_local": s.dtstart_local, "time": s.dtstart_local[11:16],
        "timezone": s.timezone, "until_local": s.until_local, "version": s.version, "lead_times_min": s.lead_times_min,
        "followup_window_min": s.followup_window_min, "grace_window_min": s.grace_window_min,
        "max_snoozes": s.max_snoozes, "snooze_min": s.snooze_min, "escalate_on_unconfirmed": s.escalate_on_unconfirmed,
        "paused": s.paused_at is not None, "ended": s.ended_at is not None,
        "medication_id": s.medication_id, "routine_id": s.routine_id, "calendar_event_id": s.calendar_event_id,
    }


ROUTINE_ICONS = {"wake", "hygiene", "meal", "breakfast", "lunch", "dinner", "walk", "rest", "family", "bedtime", "prayer",
                 "water", "tea", "exercise", "music", "routine"}


def describe_occurrences(db: Session, occs: list[Occurrence]) -> list[dict[str, Any]]:
    """Attach caregiver-entered titles/details (verbatim) to occurrences."""
    sched_ids = {o.schedule_id for o in occs}
    schedules = {s.id: s for s in db.scalars(select(Schedule).where(Schedule.id.in_(sched_ids)))} if sched_ids else {}
    med_ids = {s.medication_id for s in schedules.values() if s.medication_id}
    rou_ids = {s.routine_id for s in schedules.values() if s.routine_id}
    evt_ids = {s.calendar_event_id for s in schedules.values() if s.calendar_event_id}
    meds = {m.id: m for m in db.scalars(select(Medication).where(Medication.id.in_(med_ids)))} if med_ids else {}
    rous = {r.id: r for r in db.scalars(select(Routine).where(Routine.id.in_(rou_ids)))} if rou_ids else {}
    evts = {e.id: e for e in db.scalars(select(CalendarEvent).where(CalendarEvent.id.in_(evt_ids)))} if evt_ids else {}
    out = []
    for o in occs:
        s = schedules.get(o.schedule_id)
        item: dict[str, Any] = {
            "id": o.id, "schedule_id": o.schedule_id, "schedule_version": o.schedule_version, "kind": o.kind,
            "scheduled_for_utc": o.scheduled_for_utc.isoformat(), "status": o.status, "status_reason": o.status_reason,
            "late": o.late, "fired_late": o.fired_late, "snooze_count": o.snooze_count,
            "last_event_at": o.last_event_at.isoformat() if o.last_event_at else None,
        }
        if s is not None:
            tz = ZoneInfo(s.timezone)
            item.update({
                "scheduled_for_local": o.scheduled_for_utc.astimezone(tz).strftime("%Y-%m-%dT%H:%M"),
                "lead_times_min": s.lead_times_min, "grace_window_min": s.grace_window_min,
                "followup_window_min": s.followup_window_min, "max_snoozes": s.max_snoozes, "snooze_min": s.snooze_min,
            })
            if s.medication_id and (m := meds.get(s.medication_id)):
                item.update({"title": m.name, "dosage_text": m.dosage_text, "instructions_text": m.instructions_text,
                             "icon": "medication", "ref_id": m.id})
            elif s.routine_id and (r := rous.get(s.routine_id)):
                item.update({"title": r.name, "detail": r.description, "steps": r.steps, "icon": r.icon, "ref_id": r.id})
            elif s.calendar_event_id and (e := evts.get(s.calendar_event_id)):
                item.update({"title": e.title, "detail": e.notes, "event_kind": e.kind, "location": e.location,
                             "family_member_id": e.family_member_id, "icon": e.kind, "ref_id": e.id})
        out.append(item)
    return out


def occurrences_between(db: Session, patient_id: str, start: datetime, end_: datetime, kind: str | None = None,
                        status: str | None = None, include_cancelled: bool = False) -> list[Occurrence]:
    q = select(Occurrence).where(Occurrence.patient_id == patient_id, Occurrence.scheduled_for_utc >= start,
                                 Occurrence.scheduled_for_utc <= end_).order_by(Occurrence.scheduled_for_utc)
    if kind:
        q = q.where(Occurrence.kind == kind)
    if status:
        q = q.where(Occurrence.status == status)
    elif not include_cancelled:
        q = q.where(Occurrence.status != "cancelled")
    return list(db.scalars(q))


def local_day_bounds(tz: str, day: str | None = None) -> tuple[datetime, datetime]:
    zone = ZoneInfo(tz)
    local_now = utcnow().astimezone(zone)
    d = datetime.fromisoformat(day).date() if day else local_now.date()
    start = datetime(d.year, d.month, d.day, tzinfo=zone)
    return start.astimezone(ZoneInfo("UTC")), (start + timedelta(days=1)).astimezone(ZoneInfo("UTC"))
