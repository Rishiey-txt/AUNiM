from __future__ import annotations

from collections.abc import Sequence
from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.audit.service import audit
from aunim.core.authz import Actor, PatientAccess, current_caregiver, current_device, require_patient
from aunim.core.clock import ensure_utc, utcnow
from aunim.core.db import get_db
from aunim.core.errors import NotFound
from aunim.core.ids import is_uuid
from aunim.patients.models import CaregiverPatientLink, Patient
from aunim.sos import service
from aunim.sos.models import SOSEvent

router = APIRouter(tags=["sos"])


class SOSIn(BaseModel):
    event_id: str
    occurred_at_utc_estimate: datetime
    clock_confidence: str = Field(default="high", pattern="^(high|low)$")
    trigger: str = Field(default="button", pattern="^(button|voice_confirmed|hardware)$")
    location: dict[str, Any] | None = None


@router.post("/v1/sync/sos", status_code=201)
def device_sos(body: SOSIn, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    """Priority lane: devices upload SOS before any other queued events."""
    if not is_uuid(body.event_id):
        raise NotFound("event_id must be a UUID")
    assert actor.patient_id
    ev = service.create_from_device(db, patient_id=actor.patient_id, device_id=actor.id, event_id=body.event_id,
                                    occurred_at=ensure_utc(body.occurred_at_utc_estimate),
                                    clock_confidence=body.clock_confidence, location=body.location, trigger=body.trigger)
    db.commit()
    return service.status_view(db, ev)


@router.get("/v1/device/sos/{event_id}")
def device_sos_status(event_id: str, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    ev = db.scalar(select(SOSEvent).where(SOSEvent.event_id == event_id, SOSEvent.patient_id == actor.patient_id))
    if ev is None:
        raise NotFound("sos")
    return service.status_view(db, ev)


@router.get("/v1/patients/{patient_id}/sos-events")
def list_sos(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.scalars(select(SOSEvent).where(SOSEvent.patient_id == access.patient_id).order_by(SOSEvent.received_at.desc()).limit(100))
    return [service.caregiver_view(db, e) for e in rows]


@router.get("/v1/sos/active")
def active_sos(actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    patient_ids = db.scalars(select(CaregiverPatientLink.patient_id).where(
        CaregiverPatientLink.caregiver_id == actor.id, CaregiverPatientLink.revoked_at.is_(None))).all()
    rows: Sequence[SOSEvent] = db.scalars(select(SOSEvent).where(SOSEvent.patient_id.in_(patient_ids),
                                             SOSEvent.status.not_in(("acknowledged", "resolved")))
                      .order_by(SOSEvent.received_at.desc())).all() if patient_ids else []
    out = []
    for e in rows:
        v = service.caregiver_view(db, e)
        p = db.get(Patient, e.patient_id)
        v["patient_name"] = p.display_name if p else None
        out.append(v)
    return out


def _get(db: Session, patient_id: str, sos_id: str) -> SOSEvent:
    e = db.get(SOSEvent, sos_id)
    if e is None or e.patient_id != patient_id:
        raise NotFound("sos")
    return e


@router.post("/v1/patients/{patient_id}/sos-events/{sos_id}/acknowledge")
def acknowledge(sos_id: str, access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> dict[str, Any]:
    # Any linked caregiver (including viewers) may acknowledge an emergency.
    e = _get(db, access.patient_id, sos_id)
    if e.status not in ("acknowledged", "resolved"):
        e.status, e.acknowledged_by, e.acknowledged_at = "acknowledged", access.actor.id, utcnow()
        audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="sos.acknowledge",
              target_type="sos_event", target_id=e.id)
        db.commit()
    return service.caregiver_view(db, e)


class ResolveIn(BaseModel):
    note: str | None = Field(default=None, max_length=500)


@router.post("/v1/patients/{patient_id}/sos-events/{sos_id}/resolve")
def resolve(sos_id: str, body: ResolveIn, access: PatientAccess = Depends(require_patient("read")),
            db: Session = Depends(get_db)) -> dict[str, Any]:
    e = _get(db, access.patient_id, sos_id)
    if e.acknowledged_at is None:
        e.acknowledged_by, e.acknowledged_at = access.actor.id, utcnow()
    e.status, e.resolved_by, e.resolved_at, e.resolution_note = "resolved", access.actor.id, utcnow(), body.note
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="sos.resolve",
          target_type="sos_event", target_id=e.id)
    db.commit()
    return service.caregiver_view(db, e)
