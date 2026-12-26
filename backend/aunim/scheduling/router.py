"""Caregiver scheduling APIs (T2.4). Medication text is stored and returned verbatim; nothing here is reachable by the
companion's action router (INV-02)."""

from __future__ import annotations

import re
from datetime import datetime, timedelta
from typing import Any, TypedDict

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.audit.service import audit, diff_fields, record_change
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.clock import ensure_utc, utcnow
from aunim.core.db import get_db
from aunim.core.errors import AppError, NotFound
from aunim.patients.models import Patient
from aunim.scheduling import service
from aunim.scheduling.models import CalendarEvent, Medication, Occurrence, ReminderEvent, Routine, Schedule
from aunim.scheduling.service import ScheduleSpec

router = APIRouter(prefix="/v1/patients/{patient_id}", tags=["scheduling"])
TIME = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")
DATE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def norm_rrule(v: str | None) -> str | None:
    if v is None or v.strip() == "":
        return None
    v = v.strip().removeprefix("RRULE:")
    if "DTSTART" in v.upper():
        raise ValueError("rrule must not contain DTSTART")
    return v


class Reminders(BaseModel):
    lead_times_min: list[int] = Field(default_factory=lambda: [0])
    followup_window_min: int = Field(default=30, ge=5, le=720)
    grace_window_min: int = Field(default=60, ge=0, le=720)
    max_snoozes: int = Field(default=2, ge=0, le=6)
    snooze_min: int = Field(default=10, ge=1, le=120)
    escalate_on_unconfirmed: bool = False


class Repeat(BaseModel):
    times: list[str] = Field(min_length=1, max_length=12)
    rrule: str | None = "FREQ=DAILY"
    start_date: str | None = None
    end_date: str | None = None

    @field_validator("times")
    @classmethod
    def _times(cls, v: list[str]) -> list[str]:
        for t in v:
            if not TIME.match(t):
                raise ValueError("times must be HH:MM (24h)")
        return sorted(set(v))

    @field_validator("start_date", "end_date")
    @classmethod
    def _date(cls, v: str | None) -> str | None:
        if v and not DATE.match(v):
            raise ValueError("dates must be YYYY-MM-DD")
        return v

    @field_validator("rrule")
    @classmethod
    def _rrule(cls, v: str | None) -> str | None:
        return norm_rrule(v)


def _tz(db: Session, patient_id: str) -> str:
    p = db.get(Patient, patient_id)
    assert p
    return p.timezone


def _today_local(tz: str) -> str:
    from zoneinfo import ZoneInfo

    return utcnow().astimezone(ZoneInfo(tz)).strftime("%Y-%m-%d")


class ScheduleOwner(TypedDict, total=False):
    medication_id: str
    routine_id: str
    calendar_event_id: str


def _specs(repeat: Repeat, rem: Reminders, tz: str) -> dict[str, ScheduleSpec]:
    start = repeat.start_date or _today_local(tz)
    until = f"{repeat.end_date}T23:59" if repeat.end_date else None
    return {t: ScheduleSpec(dtstart_local=f"{start}T{t}", rrule=repeat.rrule, until_local=until,
                            lead_times_min=rem.lead_times_min, followup_window_min=rem.followup_window_min,
                            grace_window_min=rem.grace_window_min, max_snoozes=rem.max_snoozes,
                            snooze_min=rem.snooze_min, escalate_on_unconfirmed=rem.escalate_on_unconfirmed)
            for t in repeat.times}


def _reconcile(db: Session, patient_id: str, tz: str, kind: str, owner: ScheduleOwner, specs: dict[str, ScheduleSpec]) -> None:
    """One schedule per time of day. Kept times get a versioned edit, removed times end, new times start."""
    existing = {s.dtstart_local[11:16]: s for s in service.schedules_for(db, **owner)}
    for t, s in existing.items():
        if t in specs:
            service.edit_schedule(db, s, specs[t])
        else:
            service.end(db, s, "time_removed")
    for t, spec in specs.items():
        if t not in existing:
            try:
                service.create_schedule(db, patient_id=patient_id, tz=tz, kind=kind, spec=spec, **owner)
            except ValueError as exc:
                raise AppError(str(exc), code="invalid_schedule") from exc


def _schedule_summary(db: Session, owner: ScheduleOwner, tz: str) -> dict[str, Any]:
    scheds = service.schedules_for(db, **owner)
    start, end = service.local_day_bounds(tz)
    today: list[Occurrence] = []
    for s in scheds:
        today += list(db.scalars(select(Occurrence).where(Occurrence.schedule_id == s.id,
                                                          Occurrence.scheduled_for_utc >= start,
                                                          Occurrence.scheduled_for_utc < end)))
    nxt = None
    for s in scheds:
        o = db.scalar(select(Occurrence).where(Occurrence.schedule_id == s.id, Occurrence.scheduled_for_utc >= utcnow(),
                                               Occurrence.status == "scheduled").order_by(Occurrence.scheduled_for_utc))
        if o and (nxt is None or o.scheduled_for_utc < nxt.scheduled_for_utc):
            nxt = o
    return {
        "schedules": [service.serialize_schedule(s) for s in scheds],
        "times": [s.dtstart_local[11:16] for s in scheds],
        "rrule": scheds[0].rrule if scheds else None,
        "reminders": {k: getattr(scheds[0], k) for k in Reminders.model_fields} if scheds else None,
        "paused": bool(scheds) and all(s.paused_at for s in scheds),
        "today": service.describe_occurrences(db, sorted(today, key=lambda o: o.scheduled_for_utc)),
        "next_due_utc": nxt.scheduled_for_utc.isoformat() if nxt else None,
    }


# --- medications --------------------------------------------------------------------------------------------------


class MedicationIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    dosage_text: str = Field(min_length=1, max_length=500)
    instructions_text: str | None = Field(default=None, max_length=2000)
    repeat: Repeat
    reminders: Reminders = Field(default_factory=Reminders)


class MedicationPatch(BaseModel):
    name: str | None = Field(default=None, max_length=200)
    dosage_text: str | None = Field(default=None, max_length=500)
    instructions_text: str | None = Field(default=None, max_length=2000)
    repeat: Repeat | None = None
    reminders: Reminders | None = None


def serialize_med(db: Session, m: Medication, tz: str) -> dict[str, Any]:
    return {"id": m.id, "name": m.name, "dosage_text": m.dosage_text, "instructions_text": m.instructions_text,
            "active": m.active, "start_date": m.start_date, "end_date": m.end_date,
            "paused": m.paused_at is not None, "discontinued": m.discontinued_at is not None,
            "updated_at": m.updated_at.isoformat(), **_schedule_summary(db, {"medication_id": m.id}, tz)}


def _med(db: Session, patient_id: str, med_id: str) -> Medication:
    m = db.get(Medication, med_id)
    if m is None or m.patient_id != patient_id:
        raise NotFound("medication")
    return m


@router.get("/medications")
def list_medications(include_discontinued: bool = False, access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                     db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    tz = _tz(db, access.patient_id)
    q = select(Medication).where(Medication.patient_id == access.patient_id).order_by(Medication.name)
    if not include_discontinued:
        q = q.where(Medication.discontinued_at.is_(None))
    return [serialize_med(db, m, tz) for m in db.scalars(q)]


@router.post("/medications", status_code=201)
def create_medication(body: MedicationIn, access: PatientAccess = Depends(require_patient("write")),
                      db: Session = Depends(get_db)) -> dict[str, Any]:
    tz = _tz(db, access.patient_id)
    m = Medication(patient_id=access.patient_id, name=body.name.strip(), dosage_text=body.dosage_text,
                   instructions_text=body.instructions_text, start_date=body.repeat.start_date,
                   end_date=body.repeat.end_date, created_by=access.actor.id)
    db.add(m)
    db.flush()
    _reconcile(db, access.patient_id, tz, "medication", {"medication_id": m.id}, _specs(body.repeat, body.reminders, tz))
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="medication.create",
          target_type="medication", target_id=m.id, diff={"times": body.repeat.times, "rrule": body.repeat.rrule})
    record_change(db, access.patient_id, "medication", m.id)
    db.commit()
    return serialize_med(db, m, tz)


@router.patch("/medications/{med_id}")
def update_medication(med_id: str, body: MedicationPatch, access: PatientAccess = Depends(require_patient("write")),
                      db: Session = Depends(get_db)) -> dict[str, Any]:
    tz = _tz(db, access.patient_id)
    m = _med(db, access.patient_id, med_id)
    if m.discontinued_at:
        raise AppError("This medication was discontinued", code="discontinued")
    fields = body.model_dump(exclude_unset=True, exclude={"repeat", "reminders"})
    before = {k: getattr(m, k) for k in fields}
    for k, v in fields.items():
        setattr(m, k, v)
    if body.repeat or body.reminders:
        current = _schedule_summary(db, {"medication_id": m.id}, tz)
        repeat = body.repeat or Repeat(times=current["times"] or ["08:00"], rrule=current["rrule"],
                                       start_date=m.start_date, end_date=m.end_date)
        rem = body.reminders or Reminders(**(current["reminders"] or {}))
        if body.repeat:
            m.start_date, m.end_date = body.repeat.start_date or m.start_date, body.repeat.end_date
            repeat.start_date = repeat.start_date or m.start_date
        _reconcile(db, access.patient_id, tz, "medication", {"medication_id": m.id}, _specs(repeat, rem, tz))
        fields["schedule"] = {"times": repeat.times, "rrule": repeat.rrule}
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="medication.update",
          target_type="medication", target_id=m.id, diff=diff_fields(before, fields))
    record_change(db, access.patient_id, "medication", m.id)
    db.commit()
    return serialize_med(db, m, tz)


@router.post("/medications/{med_id}/{action}")
def medication_action(med_id: str, action: str, access: PatientAccess = Depends(require_patient("write")),
                      db: Session = Depends(get_db)) -> dict[str, Any]:
    if action not in {"pause", "resume", "discontinue"}:
        raise NotFound("action")
    tz = _tz(db, access.patient_id)
    m = _med(db, access.patient_id, med_id)
    for s in service.schedules_for(db, medication_id=m.id):
        if action == "pause":
            service.pause(db, s)
        elif action == "resume":
            service.resume(db, s)
        else:
            service.end(db, s, "discontinued")
    if action == "pause":
        m.paused_at = utcnow()
    elif action == "resume":
        m.paused_at = None
    else:
        m.discontinued_at, m.active = utcnow(), False
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action=f"medication.{action}",
          target_type="medication", target_id=m.id)
    record_change(db, access.patient_id, "medication", m.id)
    db.commit()
    return serialize_med(db, m, tz)


# --- routines ------------------------------------------------------------------------------------------------------


class RoutineIn(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    description: str | None = Field(default=None, max_length=500)
    steps: list[str] = Field(default_factory=list, max_length=20)
    icon: str = "routine"
    repeat: Repeat
    reminders: Reminders = Field(default_factory=lambda: Reminders(followup_window_min=60))


class RoutinePatch(BaseModel):
    name: str | None = Field(default=None, max_length=200)
    description: str | None = Field(default=None, max_length=500)
    steps: list[str] | None = None
    icon: str | None = None
    repeat: Repeat | None = None
    reminders: Reminders | None = None
    active: bool | None = None


def serialize_routine(db: Session, r: Routine, tz: str) -> dict[str, Any]:
    return {"id": r.id, "name": r.name, "description": r.description, "steps": r.steps, "icon": r.icon,
            "active": r.active, "updated_at": r.updated_at.isoformat(), **_schedule_summary(db, {"routine_id": r.id}, tz)}


@router.get("/routines")
def list_routines(access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                  db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    tz = _tz(db, access.patient_id)
    rows = [serialize_routine(db, r, tz) for r in db.scalars(select(Routine).where(Routine.patient_id == access.patient_id))]
    return sorted(rows, key=lambda r: (not r["active"], (r["times"] or ["99:99"])[0]))


@router.post("/routines", status_code=201)
def create_routine(body: RoutineIn, access: PatientAccess = Depends(require_patient("write")),
                   db: Session = Depends(get_db)) -> dict[str, Any]:
    tz = _tz(db, access.patient_id)
    r = Routine(patient_id=access.patient_id, name=body.name.strip(), description=body.description,
                steps=[{"text": s} for s in body.steps if s.strip()],
                icon=body.icon if body.icon in service.ROUTINE_ICONS else "routine", created_by=access.actor.id)
    db.add(r)
    db.flush()
    _reconcile(db, access.patient_id, tz, "routine", {"routine_id": r.id}, _specs(body.repeat, body.reminders, tz))
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="routine.create",
          target_type="routine", target_id=r.id)
    record_change(db, access.patient_id, "routine", r.id)
    db.commit()
    return serialize_routine(db, r, tz)


@router.patch("/routines/{routine_id}")
def update_routine(routine_id: str, body: RoutinePatch, access: PatientAccess = Depends(require_patient("write")),
                   db: Session = Depends(get_db)) -> dict[str, Any]:
    tz = _tz(db, access.patient_id)
    r = db.get(Routine, routine_id)
    if r is None or r.patient_id != access.patient_id:
        raise NotFound("routine")
    fields = body.model_dump(exclude_unset=True, exclude={"repeat", "reminders", "steps", "active"})
    before = {k: getattr(r, k) for k in fields}
    for k, v in fields.items():
        setattr(r, k, v)
    if body.steps is not None:
        r.steps = [{"text": s} for s in body.steps if s.strip()]
    if body.active is not None and body.active != r.active:
        r.active = body.active
        for s in service.schedules_for(db, routine_id=r.id):
            service.resume(db, s) if body.active else service.pause(db, s)
    if body.repeat or body.reminders:
        current = _schedule_summary(db, {"routine_id": r.id}, tz)
        repeat = body.repeat or Repeat(times=current["times"] or ["08:00"], rrule=current["rrule"])
        rem = body.reminders or Reminders(**(current["reminders"] or {}))
        _reconcile(db, access.patient_id, tz, "routine", {"routine_id": r.id}, _specs(repeat, rem, tz))
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="routine.update",
          target_type="routine", target_id=r.id, diff=diff_fields(before, fields))
    record_change(db, access.patient_id, "routine", r.id)
    db.commit()
    return serialize_routine(db, r, tz)


@router.delete("/routines/{routine_id}", status_code=204)
def delete_routine(routine_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    r = db.get(Routine, routine_id)
    if r is None or r.patient_id != access.patient_id:
        raise NotFound("routine")
    for s in service.schedules_for(db, routine_id=r.id):
        service.end(db, s, "routine_deleted")
    r.active = False
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="routine.delete",
          target_type="routine", target_id=r.id)
    record_change(db, access.patient_id, "routine", r.id, "delete")
    db.commit()


# --- calendar events ---------------------------------------------------------------------------------------------


class EventIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    kind: str = Field(default="general", pattern="^(general|birthday|anniversary|visit|appointment)$")
    starts_at_local: str = Field(pattern=r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$")
    ends_at_local: str | None = Field(default=None, pattern=r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$")
    all_day: bool = False
    rrule: str | None = None
    location: str | None = Field(default=None, max_length=200)
    notes: str | None = Field(default=None, max_length=2000)
    family_member_id: str | None = None
    remind: bool = True
    reminders: Reminders = Field(default_factory=lambda: Reminders(lead_times_min=[60, 0]))

    @field_validator("rrule")
    @classmethod
    def _rr(cls, v: str | None) -> str | None:
        return norm_rrule(v)


class EventPatch(BaseModel):
    title: str | None = Field(default=None, max_length=200)
    kind: str | None = Field(default=None, pattern="^(general|birthday|anniversary|visit|appointment)$")
    starts_at_local: str | None = Field(default=None, pattern=r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$")
    ends_at_local: str | None = None
    all_day: bool | None = None
    rrule: str | None = None
    location: str | None = None
    notes: str | None = None
    family_member_id: str | None = None
    reminders: Reminders | None = None


def serialize_event(db: Session, e: CalendarEvent) -> dict[str, Any]:
    scheds = service.schedules_for(db, calendar_event_id=e.id)
    return {"id": e.id, "title": e.title, "kind": e.kind, "starts_at_local": e.starts_at_local,
            "ends_at_local": e.ends_at_local, "all_day": e.all_day, "rrule": e.rrule, "location": e.location,
            "notes": e.notes, "family_member_id": e.family_member_id, "cancelled": e.cancelled_at is not None,
            "remind": bool(scheds), "schedule": service.serialize_schedule(scheds[0]) if scheds else None,
            "updated_at": e.updated_at.isoformat()}


def _event_spec(e: CalendarEvent, rem: Reminders) -> ScheduleSpec:
    start = e.starts_at_local if not e.all_day else f"{e.starts_at_local[:10]}T09:00"
    return ScheduleSpec(dtstart_local=start, rrule=e.rrule, lead_times_min=rem.lead_times_min,
                        followup_window_min=rem.followup_window_min, grace_window_min=rem.grace_window_min,
                        max_snoozes=rem.max_snoozes, snooze_min=rem.snooze_min,
                        escalate_on_unconfirmed=rem.escalate_on_unconfirmed)


@router.get("/calendar-events")
def list_events(start: str | None = None, end: str | None = None,
                access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    q = select(CalendarEvent).where(CalendarEvent.patient_id == access.patient_id, CalendarEvent.cancelled_at.is_(None))
    rows = list(db.scalars(q.order_by(CalendarEvent.starts_at_local)))
    if start:
        rows = [e for e in rows if e.rrule or e.starts_at_local[:10] >= start[:10]]
    if end:
        rows = [e for e in rows if e.starts_at_local[:10] <= end[:10]]
    return [serialize_event(db, e) for e in rows]


@router.post("/calendar-events", status_code=201)
def create_event(body: EventIn, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    tz = _tz(db, access.patient_id)
    e = CalendarEvent(patient_id=access.patient_id, created_by=access.actor.id,
                      **body.model_dump(exclude={"remind", "reminders"}))
    db.add(e)
    db.flush()
    if body.remind:
        try:
            service.create_schedule(db, patient_id=access.patient_id, tz=tz, kind="event", spec=_event_spec(e, body.reminders),
                                    calendar_event_id=e.id)
        except ValueError as exc:
            raise AppError(str(exc), code="invalid_schedule") from exc
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="event.create",
          target_type="calendar_event", target_id=e.id)
    record_change(db, access.patient_id, "calendar_event", e.id)
    db.commit()
    return serialize_event(db, e)


@router.patch("/calendar-events/{event_id}")
def update_event(event_id: str, body: EventPatch, access: PatientAccess = Depends(require_patient("write")),
                 db: Session = Depends(get_db)) -> dict[str, Any]:
    e = db.get(CalendarEvent, event_id)
    if e is None or e.patient_id != access.patient_id or e.cancelled_at:
        raise NotFound("event")
    fields = body.model_dump(exclude_unset=True, exclude={"reminders"})
    if "rrule" in fields:
        fields["rrule"] = norm_rrule(fields["rrule"])
    before = {k: getattr(e, k) for k in fields}
    for k, v in fields.items():
        setattr(e, k, v)
    for s in service.schedules_for(db, calendar_event_id=e.id):
        rem = body.reminders or Reminders(lead_times_min=s.lead_times_min, followup_window_min=s.followup_window_min,
                                          grace_window_min=s.grace_window_min, max_snoozes=s.max_snoozes,
                                          snooze_min=s.snooze_min, escalate_on_unconfirmed=s.escalate_on_unconfirmed)
        service.edit_schedule(db, s, _event_spec(e, rem))
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="event.update",
          target_type="calendar_event", target_id=e.id, diff=diff_fields(before, fields))
    record_change(db, access.patient_id, "calendar_event", e.id)
    db.commit()
    return serialize_event(db, e)


@router.delete("/calendar-events/{event_id}", status_code=204)
def cancel_event(event_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    e = db.get(CalendarEvent, event_id)
    if e is None or e.patient_id != access.patient_id:
        raise NotFound("event")
    e.cancelled_at = utcnow()
    for s in service.schedules_for(db, calendar_event_id=e.id):
        service.end(db, s, "event_cancelled")
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="event.cancel",
          target_type="calendar_event", target_id=e.id)
    record_change(db, access.patient_id, "calendar_event", e.id, "delete")
    db.commit()


# --- schedules & occurrences ------------------------------------------------------------------------------------------


@router.get("/schedules")
def list_schedules(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.scalars(select(Schedule).where(Schedule.patient_id == access.patient_id, Schedule.ended_at.is_(None)))
    return [service.serialize_schedule(s) for s in rows]


@router.get("/occurrences")
def list_occurrences(
    from_: str | None = Query(default=None, alias="from"),
    to: str | None = None,
    day: str | None = None,
    kind: str | None = None,
    status: str | None = None,
    include_cancelled: bool = False,
    access: PatientAccess = Depends(require_patient("read", allow_device=True)),
    db: Session = Depends(get_db),
) -> list[dict[str, Any]]:
    tz = _tz(db, access.patient_id)
    day_start, day_end = service.local_day_bounds(tz, day)
    start = ensure_utc(datetime.fromisoformat(from_)) if from_ else day_start
    end = ensure_utc(datetime.fromisoformat(to)) if to else (day_end if day else start + timedelta(days=1))
    if end - start > timedelta(days=62):
        raise AppError("Range too large (max 62 days)", code="range_too_large")
    occs = service.occurrences_between(db, access.patient_id, start, end, kind, status, include_cancelled)
    return service.describe_occurrences(db, occs)


@router.get("/occurrences/{occurrence_id}/events")
def occurrence_events(occurrence_id: str, access: PatientAccess = Depends(require_patient("read")),
                      db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    o = db.get(Occurrence, occurrence_id)
    if o is None or o.patient_id != access.patient_id:
        raise NotFound("occurrence")
    rows = db.scalars(select(ReminderEvent).where(ReminderEvent.occurrence_id == o.id).order_by(ReminderEvent.occurred_at_utc))
    return [{"type": r.type, "occurred_at_utc": r.occurred_at_utc.isoformat(), "received_at": r.received_at.isoformat(),
             "source": "device" if r.device_id else "server", "clock_confidence": r.clock_confidence,
             "late": bool(o.late and r.device_id)} for r in rows]
