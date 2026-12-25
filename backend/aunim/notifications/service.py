"""Caregiver notification dispatch.

Channels are adapters. `in_app` is always available: the caregiver app polls its inbox and posts a delivery receipt.
External channels (FCM push, SMS/call) are pluggable per OD-08; when no provider is configured they are simply not
attempted — the system never pretends a message went out on a channel it does not have.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any, Protocol

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from aunim.core.clock import utcnow
from aunim.core.logging import log
from aunim.notifications.models import Notification, NotificationAttempt
from aunim.patients.models import CaregiverPatientLink


class ExternalChannel(Protocol):
    name: str

    def send(self, caregiver_id: str, title: str, body: str, data: dict[str, Any]) -> tuple[bool, str | None, str | None]:
        """Return (accepted, provider_message_id, error)."""
        ...


_external: list[ExternalChannel] = []


def register_channel(channel: ExternalChannel) -> None:
    _external.append(channel)


def linked_caregivers(db: Session, patient_id: str) -> list[str]:
    return list(db.scalars(select(CaregiverPatientLink.caregiver_id).where(
        CaregiverPatientLink.patient_id == patient_id, CaregiverPatientLink.revoked_at.is_(None),
        CaregiverPatientLink.accepted_at.is_not(None))))


def notify(
    db: Session,
    *,
    patient_id: str,
    kind: str,
    title: str,
    body: str,
    priority: str = "normal",
    ref_type: str | None = None,
    ref_id: str | None = None,
    dedupe_key: str | None = None,
    sos_event_id: str | None = None,
    occurrence_id: str | None = None,
    recipients: Iterable[str] | None = None,
    data: dict[str, Any] | None = None,
) -> list[Notification]:
    created: list[Notification] = []
    for caregiver_id in recipients if recipients is not None else linked_caregivers(db, patient_id):
        key = f"{dedupe_key}:{caregiver_id}" if dedupe_key else None
        if key and db.scalar(select(Notification.id).where(Notification.dedupe_key == key)):
            continue
        n = Notification(patient_id=patient_id, caregiver_id=caregiver_id, kind=kind, priority=priority, title=title,
                         body=body, ref_type=ref_type, ref_id=ref_id, dedupe_key=key, data=data or {})
        try:
            with db.begin_nested():
                db.add(n)
                db.flush()
        except IntegrityError:
            continue
        db.add(NotificationAttempt(notification_id=n.id, sos_event_id=sos_event_id, occurrence_id=occurrence_id,
                                   channel="in_app", recipient_caregiver_id=caregiver_id, status="sent"))
        for ch in _external:
            try:
                ok, provider_id, err = ch.send(caregiver_id, title, body, {"notification_id": n.id, **(data or {})})
            except Exception as exc:  # noqa: BLE001 - provider failures are recorded, never raised to the patient
                ok, provider_id, err = False, None, type(exc).__name__
            db.add(NotificationAttempt(notification_id=n.id, sos_event_id=sos_event_id, occurrence_id=occurrence_id,
                                       channel=ch.name, recipient_caregiver_id=caregiver_id,
                                       provider_message_id=provider_id, status="sent" if ok else "failed", error=err))
        created.append(n)
    log("notifications.dispatched", patient_id=patient_id, kind=kind, count=len(created))
    return created


def mark_delivered(db: Session, caregiver_id: str, ids: list[str]) -> list[Notification]:
    now = utcnow()
    rows = list(db.scalars(select(Notification).where(Notification.id.in_(ids), Notification.caregiver_id == caregiver_id)))
    for n in rows:
        if n.delivered_at is None:
            n.delivered_at = now
            for a in db.scalars(select(NotificationAttempt).where(NotificationAttempt.notification_id == n.id,
                                                                  NotificationAttempt.channel == "in_app")):
                a.status, a.delivered_at = "delivered", now
    return rows


def serialize(n: Notification) -> dict[str, Any]:
    return {"id": n.id, "patient_id": n.patient_id, "kind": n.kind, "priority": n.priority, "title": n.title,
            "body": n.body, "ref_type": n.ref_type, "ref_id": n.ref_id, "data": n.data,
            "created_at": n.created_at.isoformat(), "delivered_at": n.delivered_at.isoformat() if n.delivered_at else None,
            "read_at": n.read_at.isoformat() if n.read_at else None}


REQUEST_LABELS = {"water": "would like some water", "food": "would like something to eat",
                  "toilet": "needs help to use the toilet", "company": "would like some company",
                  "pain": "says they are in pain", "other": "asked for help"}


def caregiver_request(db: Session, *, patient_id: str, patient_name: str, device_id: str | None, event_id: str,
                      reason_code: str) -> dict[str, Any]:
    """Non-emergency request from the patient (e.g. wants water). Rate-limited; never a substitute for SOS."""
    from datetime import timedelta

    from sqlalchemy import func

    from aunim.activity.models import ActivityEvent
    from aunim.core.config import get_settings

    hour_ago = utcnow() - timedelta(hours=1)
    recent = db.scalar(select(func.count(func.distinct(Notification.ref_id))).where(
        Notification.patient_id == patient_id, Notification.kind == "request", Notification.created_at >= hour_ago)) or 0
    if recent >= get_settings().request_rate_limit_per_hour:
        return {"status": "rate_limited", "notification_ids": []}
    created = notify(db, patient_id=patient_id, kind="request", priority="high",
                     title=f"{patient_name} {REQUEST_LABELS.get(reason_code, REQUEST_LABELS['other'])}",
                     body="Request made through AUNiM. Please check on them.", ref_type="request", ref_id=event_id,
                     dedupe_key=f"req:{event_id}", data={"reason_code": reason_code})
    if not db.scalar(select(ActivityEvent.id).where(ActivityEvent.event_id == event_id)):
        db.add(ActivityEvent(patient_id=patient_id, device_id=device_id, event_id=event_id, type="caregiver_request",
                             occurred_at_utc=utcnow(), payload={"reason_code": reason_code}))
    return {"status": "sent" if created else "no_caregivers", "notification_ids": [n.id for n in created]}
