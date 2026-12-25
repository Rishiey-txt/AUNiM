"""SOS dispatch, honest status derivation and escalation (T6.3, INV-09)."""

from __future__ import annotations

from datetime import datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.auth.models import Caregiver
from aunim.core.clock import utcnow
from aunim.core.logging import log
from aunim.notifications import service as notifications
from aunim.notifications.models import Notification, NotificationAttempt
from aunim.patients.models import Patient
from aunim.sos.models import SOSEvent

DEFAULT_POLICY = {"escalate_after_min": 2, "max_escalations": 3}


def _policy(p: Patient) -> dict[str, Any]:
    return {**DEFAULT_POLICY, **(p.sos_policy or {})}


def message(p: Patient, ev: SOSEvent) -> str:
    local = ev.created_at_utc.astimezone(ZoneInfo(p.timezone)).strftime("%d %b %Y, %I:%M %p")
    loc = ""
    if ev.location and _policy(p).get("location_enabled"):
        loc = f" Location: {ev.location.get('lat')}, {ev.location.get('lng')}."
    return (f"AUNiM Emergency Alert — {p.display_name} has requested help. Please contact them now. "
            f"Time: {local}.{loc}")


def dispatch(db: Session, ev: SOSEvent) -> None:
    p = db.get(Patient, ev.patient_id)
    assert p
    created = notifications.notify(db, patient_id=p.id, kind="sos", priority="critical",
                                   title=f"SOS — {p.display_name} needs help", body=message(p, ev), ref_type="sos_event",
                                   ref_id=ev.id, sos_event_id=ev.id, dedupe_key=f"sos:{ev.id}:{ev.escalation_count}",
                                   data={"sos_event_id": ev.id, "escalation": ev.escalation_count})
    ev.last_dispatch_at = utcnow()
    log("sos.dispatched", sos_event_id=ev.id, patient_id=p.id, count=len(created), attempt=ev.escalation_count)
    refresh_status(db, ev.id)


def refresh_status(db: Session, sos_event_id: str) -> SOSEvent | None:
    ev = db.get(SOSEvent, sos_event_id)
    if ev is None or ev.status in ("acknowledged", "resolved"):
        return ev
    attempts = list(db.scalars(select(NotificationAttempt).where(NotificationAttempt.sos_event_id == ev.id)))
    if any(a.status == "delivered" for a in attempts):
        ev.status = "delivered"
    elif any(a.status == "sent" for a in attempts):
        ev.status = "sent"
    elif attempts or ev.last_dispatch_at is not None:
        ev.status = "failed"
    else:
        ev.status = "queued"
    return ev


def status_view(db: Session, ev: SOSEvent) -> dict[str, Any]:
    """What the patient device may show. Names appear only for confirmed deliveries/acknowledgements."""
    delivered = db.execute(
        select(Caregiver.display_name).join(Notification, Notification.caregiver_id == Caregiver.id)
        .where(Notification.ref_id == ev.id, Notification.kind == "sos", Notification.delivered_at.is_not(None))
    ).scalars().all()
    ack_name = None
    if ev.acknowledged_by:
        cg = db.get(Caregiver, ev.acknowledged_by)
        ack_name = cg.display_name if cg else None
    return {
        "id": ev.id, "event_id": ev.event_id, "status": ev.status, "created_at_utc": ev.created_at_utc.isoformat(),
        "received_at": ev.received_at.isoformat(), "delivered_to": sorted(set(delivered)),
        "acknowledged_by_name": ack_name, "acknowledged_at": ev.acknowledged_at.isoformat() if ev.acknowledged_at else None,
        "resolved_at": ev.resolved_at.isoformat() if ev.resolved_at else None, "escalation_count": ev.escalation_count,
        "no_caregivers": not notifications.linked_caregivers(db, ev.patient_id),
    }


def caregiver_view(db: Session, ev: SOSEvent) -> dict[str, Any]:
    v = status_view(db, ev)
    attempts = db.scalars(select(NotificationAttempt).where(NotificationAttempt.sos_event_id == ev.id)
                          .order_by(NotificationAttempt.attempted_at)).all()
    names = {c.id: c.display_name for c in db.scalars(select(Caregiver).where(
        Caregiver.id.in_({a.recipient_caregiver_id for a in attempts})))} if attempts else {}
    v.update({
        "patient_id": ev.patient_id, "device_id": ev.device_id, "trigger": ev.trigger,
        "clock_confidence": ev.clock_confidence, "location": ev.location, "resolution_note": ev.resolution_note,
        "attempts": [{"channel": a.channel, "recipient": names.get(a.recipient_caregiver_id), "status": a.status,
                      "error": a.error, "attempted_at": a.attempted_at.isoformat(),
                      "delivered_at": a.delivered_at.isoformat() if a.delivered_at else None} for a in attempts],
    })
    return v


def create_from_device(db: Session, *, patient_id: str, device_id: str | None, event_id: str, occurred_at: datetime,
                       clock_confidence: str, location: dict[str, Any] | None, trigger: str) -> SOSEvent:
    existing = db.scalar(select(SOSEvent).where(SOSEvent.event_id == event_id))
    if existing is not None:
        if existing.patient_id != patient_id:
            raise ValueError("event id collision")
        return existing  # idempotent: retries never create a second alert
    p = db.get(Patient, patient_id)
    assert p
    ev = SOSEvent(patient_id=patient_id, device_id=device_id, event_id=event_id, created_at_utc=occurred_at,
                  clock_confidence=clock_confidence, trigger=trigger,
                  location=location if _policy(p).get("location_enabled") else None, status="queued")
    db.add(ev)
    db.flush()
    dispatch(db, ev)
    return ev


def escalate_due(db: Session, now: datetime | None = None) -> int:
    """Re-dispatch unacknowledged SOS events per patient policy."""
    now = now or utcnow()
    n = 0
    for ev in db.scalars(select(SOSEvent).where(SOSEvent.status.in_(("queued", "sent", "delivered", "failed")))):
        p = db.get(Patient, ev.patient_id)
        if p is None:
            continue
        pol = _policy(p)
        if ev.escalation_count >= int(pol["max_escalations"]):
            continue
        last = ev.last_dispatch_at or ev.received_at
        if now - last >= timedelta(minutes=int(pol["escalate_after_min"])):
            ev.escalation_count += 1
            dispatch(db, ev)
            n += 1
    return n
