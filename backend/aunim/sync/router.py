"""Device sync (D2.5).

Pull: caregiver-owned data for the device's patient (server wins) plus the occurrence window the device must schedule
locally. Push: append-only device events, deduplicated by client event_id, with per-event results."""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from aunim.activity.models import ActivityEvent, MealEntry
from aunim.audit.models import ChangeLog
from aunim.core.authz import Actor, current_device
from aunim.core.clock import ensure_utc, utcnow
from aunim.core.config import get_settings
from aunim.core.db import get_db
from aunim.core.errors import NotFound
from aunim.core.ids import is_uuid
from aunim.devices.models import Device
from aunim.family.models import FamilyMember
from aunim.family.router import serialize_family
from aunim.media.models import Media
from aunim.media.service import describe
from aunim.memories.service import patient_visible, serialize_memory
from aunim.notifications import service as notifications
from aunim.patients.models import Patient
from aunim.patients.router import serialize_patient
from aunim.scheduling.models import CalendarEvent, Medication, Occurrence, ReminderEvent, Routine
from aunim.scheduling.reducer import DEVICE_EVENTS
from aunim.scheduling.service import apply_events, describe_occurrences

router = APIRouter(tags=["sync"])
CLOCK_SKEW_LOW_MS = 120_000


def _device(db: Session, actor: Actor) -> Device:
    d = db.get(Device, actor.id)
    assert d
    return d


@router.get("/v1/sync/pull")
def pull(cursor: int | None = None, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    assert actor.patient_id
    pid = actor.patient_id
    now = utcnow()
    patient = db.get(Patient, pid)
    assert patient
    latest = db.scalar(select(func.max(ChangeLog.seq)).where(ChangeLog.patient_id == pid)) or 0
    changed: set[str] | None = None
    tombstones: list[dict[str, str]] = []
    if cursor is not None:
        rows = db.execute(select(ChangeLog.entity, ChangeLog.entity_id, ChangeLog.op)
                          .where(ChangeLog.patient_id == pid, ChangeLog.seq > cursor)).all()
        changed = {e for e, _, _ in rows}
        last_op: dict[tuple[str, str], str] = {}
        for e, eid, op in rows:
            last_op[(e, eid)] = op
        tombstones = [{"entity": e, "id": i} for (e, i), op in last_op.items() if op == "delete"]

    def wants(*entities: str) -> bool:
        return changed is None or bool(changed & set(entities))

    window_start = now - timedelta(hours=24)
    window_end = now + timedelta(hours=get_settings().device_window_hours)
    occs = list(db.scalars(select(Occurrence).where(Occurrence.patient_id == pid, Occurrence.scheduled_for_utc >= window_start,
                                                    Occurrence.scheduled_for_utc <= window_end)
                           .order_by(Occurrence.scheduled_for_utc)))
    body: dict[str, Any] = {
        "cursor": latest,
        "full": changed is None,
        "server_time_utc": now.isoformat(),
        "tombstones": tombstones,
        # The occurrence window is always sent in full so the device can rebuild its OS schedule deterministically.
        "occurrences": {"window_start_utc": window_start.isoformat(), "window_end_utc": window_end.isoformat(),
                        "items": describe_occurrences(db, occs)},
    }
    if wants("patient"):
        body["patient"] = serialize_patient(db, patient, "device")
    if wants("family_member"):
        body["family"] = [serialize_family(db, f) for f in db.scalars(
            select(FamilyMember).where(FamilyMember.patient_id == pid, FamilyMember.archived_at.is_(None)))]
    if wants("memory"):
        body["memories"] = [serialize_memory(db, m) for m in patient_visible(db, pid)]
    if wants("calendar_event", "schedule"):
        body["events"] = [{"id": e.id, "title": e.title, "kind": e.kind, "starts_at_local": e.starts_at_local,
                           "ends_at_local": e.ends_at_local, "location": e.location, "notes": e.notes,
                           "family_member_id": e.family_member_id, "rrule": e.rrule}
                          for e in db.scalars(select(CalendarEvent).where(CalendarEvent.patient_id == pid,
                                                                          CalendarEvent.cancelled_at.is_(None)))]
    if wants("medication"):
        body["medications"] = [{"id": m.id, "name": m.name, "dosage_text": m.dosage_text,
                                "instructions_text": m.instructions_text}
                               for m in db.scalars(select(Medication).where(Medication.patient_id == pid,
                                                                            Medication.discontinued_at.is_(None)))]
    if wants("routine"):
        body["routines"] = [{"id": r.id, "name": r.name, "description": r.description, "steps": r.steps, "icon": r.icon}
                            for r in db.scalars(select(Routine).where(Routine.patient_id == pid, Routine.active.is_(True)))]
    d = _device(db, actor)
    d.last_sync_at = now
    db.commit()
    return body


class DeviceEvent(BaseModel):
    event_id: str
    type: str = Field(max_length=48)
    occurred_at_device: datetime
    occurred_at_utc_estimate: datetime
    clock_confidence: str = Field(default="high", pattern="^(high|low)$")
    payload: dict[str, Any] = Field(default_factory=dict)


class EventBatch(BaseModel):
    device_clock_utc: datetime
    events: list[DeviceEvent] = Field(max_length=500)


ACTIVITY_TYPES = {"activity.memory_viewed", "activity.memory_played", "activity.orientation_played", "activity.limited_mode"}


@router.post("/v1/sync/events")
def push_events(body: EventBatch, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    assert actor.patient_id
    now = utcnow()
    d = _device(db, actor)
    offset_ms = int((now - ensure_utc(body.device_clock_utc)).total_seconds() * 1000)
    d.clock_offset_ms, d.last_seen_at = offset_ms, now
    skewed = abs(offset_ms) > CLOCK_SKEW_LOW_MS
    results: list[dict[str, Any]] = []
    touched: dict[str, Occurrence] = {}
    for ev in body.events:
        if not is_uuid(ev.event_id):
            results.append({"event_id": ev.event_id, "result": "rejected", "error": "event_id must be a UUID"})
            continue
        confidence = "low" if skewed or ev.clock_confidence == "low" else "high"
        at = ensure_utc(ev.occurred_at_utc_estimate)
        try:
            if ev.type.startswith("reminder."):
                etype = ev.type.removeprefix("reminder.")
                if etype not in DEVICE_EVENTS:
                    raise ValueError(f"unknown reminder event '{etype}'")
                occ = db.get(Occurrence, str(ev.payload.get("occurrence_id", "")))
                if occ is None or occ.patient_id != actor.patient_id:
                    raise ValueError("unknown occurrence")
                if db.scalar(select(ReminderEvent.id).where(ReminderEvent.event_id == ev.event_id)):
                    results.append({"event_id": ev.event_id, "result": "duplicate"})
                    continue
                db.add(ReminderEvent(occurrence_id=occ.id, device_id=d.id, event_id=ev.event_id, type=etype,
                                     occurred_at_utc=at, clock_confidence=confidence,
                                     payload={k: v for k, v in ev.payload.items() if k in ("occurrence_id", "lead_min", "answer")}))
                db.flush()
                touched[occ.id] = occ
            elif ev.type in ACTIVITY_TYPES:
                if db.scalar(select(ActivityEvent.id).where(ActivityEvent.event_id == ev.event_id)):
                    results.append({"event_id": ev.event_id, "result": "duplicate"})
                    continue
                payload = {k: v for k, v in ev.payload.items() if k in ("memory_id", "media_id", "duration_ms")}
                db.add(ActivityEvent(patient_id=actor.patient_id, device_id=d.id, event_id=ev.event_id,
                                     type=ev.type.removeprefix("activity."), occurred_at_utc=at, clock_confidence=confidence,
                                     payload=payload))
                db.flush()
            elif ev.type == "device.health":
                allowed = ("notifications_permission", "exact_alarm_permission", "full_screen_permission",
                           "battery_optimisation_exempt", "microphone_permission", "last_successful_fire_utc",
                           "pending_os_notifications", "platform", "platform_limit", "timezone", "app_version")
                d.reminder_health = {k: ev.payload[k] for k in allowed if k in ev.payload} | {"reported_at": at.isoformat()}
                if "app_version" in ev.payload:
                    d.app_version = str(ev.payload["app_version"])[:32]
            else:
                raise ValueError(f"unknown event type '{ev.type}'")
            results.append({"event_id": ev.event_id, "result": "accepted"})
        except ValueError as exc:
            results.append({"event_id": ev.event_id, "result": "rejected", "error": str(exc)})
    for occ in touched.values():
        apply_events(db, occ)
    db.commit()
    return {"results": results, "clock_offset_ms": offset_ms, "clock_confidence": "low" if skewed else "high",
            "occurrences": describe_occurrences(db, list(touched.values()))}


@router.get("/v1/device/media/{media_id}")
def media_url(media_id: str, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    """Fresh short-lived signed URLs for a cached item whose link expired."""
    m = db.get(Media, media_id)
    if m is None or m.patient_id != actor.patient_id:
        raise NotFound("media")
    return describe(m) or {}


@router.get("/v1/device/today")
def device_today(actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    """Meal entries recorded today (for the patient's 'what did I eat' view)."""
    from aunim.scheduling.service import local_day_bounds

    p = db.get(Patient, actor.patient_id)
    assert p
    start, end = local_day_bounds(p.timezone)
    meals = db.scalars(select(MealEntry).where(MealEntry.patient_id == p.id, MealEntry.occurred_at_utc >= start,
                                               MealEntry.occurred_at_utc < end))
    return {"meals": [{"meal": m.meal, "description": m.description, "occurred_at_utc": m.occurred_at_utc.isoformat()}
                      for m in meals]}


class HelpRequest(BaseModel):
    event_id: str
    reason_code: str = Field(pattern="^(water|food|toilet|company|pain|other)$")


@router.post("/v1/device/caregiver-request", status_code=201)
def caregiver_request(body: HelpRequest, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    assert actor.patient_id
    if not is_uuid(body.event_id):
        raise NotFound("event_id must be a UUID")
    p = db.get(Patient, actor.patient_id)
    assert p
    out = notifications.caregiver_request(db, patient_id=p.id, patient_name=p.preferred_name or p.display_name,
                                          device_id=actor.id, event_id=body.event_id, reason_code=body.reason_code)
    db.commit()
    return out


@router.get("/v1/device/caregiver-request/{event_id}")
def caregiver_request_status(event_id: str, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    from aunim.auth.models import Caregiver
    from aunim.notifications.models import Notification

    rows = db.execute(select(Notification, Caregiver.display_name).join(Caregiver, Caregiver.id == Notification.caregiver_id)
                      .where(Notification.ref_id == event_id, Notification.kind == "request",
                             Notification.patient_id == actor.patient_id)).all()
    delivered = sorted({name for n, name in rows if n.delivered_at})
    return {"status": "delivered" if delivered else ("sent" if rows else "unknown"), "delivered_to": delivered}
