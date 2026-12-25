from __future__ import annotations

from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.activity import service
from aunim.activity.models import MealEntry, Observation
from aunim.audit.service import audit, record_change
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.clock import ensure_utc, utcnow
from aunim.core.db import get_db
from aunim.core.errors import AppError, NotFound
from aunim.patients.models import Patient
from aunim.scheduling.service import local_day_bounds

router = APIRouter(prefix="/v1/patients/{patient_id}", tags=["activity"])


def _patient(db: Session, pid: str) -> Patient:
    p = db.get(Patient, pid)
    assert p
    return p


@router.get("/timeline")
def get_timeline(date: str | None = None, access: PatientAccess = Depends(require_patient("read")),
                 db: Session = Depends(get_db)) -> dict[str, Any]:
    return service.timeline(db, _patient(db, access.patient_id), date)


@router.get("/dashboard")
def get_dashboard(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> dict[str, Any]:
    return service.dashboard(db, _patient(db, access.patient_id))


@router.get("/reports/activity")
def activity_series(days: int = 7, access: PatientAccess = Depends(require_patient("read")),
                    db: Session = Depends(get_db)) -> dict[str, Any]:
    if days not in (7, 30, 90):
        raise AppError("days must be 7, 30 or 90", code="validation_error")
    return service.daily_series(db, _patient(db, access.patient_id), days)


@router.get("/reports/weekly")
def weekly(week: str | None = None, access: PatientAccess = Depends(require_patient("read")),
           db: Session = Depends(get_db)) -> dict[str, Any]:
    if week and not __import__("re").match(r"^\d{4}-W\d{2}$", week):
        raise AppError("week must look like 2026-W44", code="validation_error")
    return service.weekly_report(db, _patient(db, access.patient_id), week)


class MealIn(BaseModel):
    meal: str = Field(pattern="^(breakfast|lunch|dinner|snack|drink)$")
    description: str | None = Field(default=None, max_length=500)
    occurred_at_utc: datetime | None = None


@router.get("/meal-entries")
def list_meals(date: str | None = None, access: PatientAccess = Depends(require_patient("read", allow_device=True)),
               db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    p = _patient(db, access.patient_id)
    start, end = local_day_bounds(p.timezone, date)
    rows = db.scalars(select(MealEntry).where(MealEntry.patient_id == p.id, MealEntry.occurred_at_utc >= start,
                                              MealEntry.occurred_at_utc < end).order_by(MealEntry.occurred_at_utc))
    return [{"id": m.id, "meal": m.meal, "description": m.description, "occurred_at_utc": m.occurred_at_utc.isoformat()}
            for m in rows]


@router.post("/meal-entries", status_code=201)
def add_meal(body: MealIn, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    m = MealEntry(patient_id=access.patient_id, meal=body.meal, description=body.description, entered_by=access.actor.id,
                  occurred_at_utc=ensure_utc(body.occurred_at_utc) if body.occurred_at_utc else utcnow())
    db.add(m)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="meal.create",
          target_type="meal_entry", target_id=m.id)
    record_change(db, access.patient_id, "meal_entry", m.id)
    db.commit()
    return {"id": m.id, "meal": m.meal, "description": m.description, "occurred_at_utc": m.occurred_at_utc.isoformat()}


@router.delete("/meal-entries/{meal_id}", status_code=204)
def delete_meal(meal_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    m = db.get(MealEntry, meal_id)
    if m is None or m.patient_id != access.patient_id:
        raise NotFound("meal")
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="meal.delete",
          target_type="meal_entry", target_id=m.id)
    record_change(db, access.patient_id, "meal_entry", m.id, "delete")
    db.delete(m)
    db.commit()


class ObservationIn(BaseModel):
    summary_text: str = Field(min_length=1, max_length=2000)
    label: str = Field(default="note", pattern="^(positive|note|concern)$")
    observed_at: datetime | None = None


def serialize_obs(o: Observation) -> dict[str, Any]:
    return {"id": o.id, "summary_text": o.summary_text, "label": o.label, "source": o.source, "rule_id": o.rule_id,
            "limitations_text": o.limitations_text, "observed_at": o.observed_at.isoformat(),
            "created_by": o.created_by, "created_at": o.created_at.isoformat(),
            "disclaimer": "Observation for caregiver attention, not a clinical assessment."}


@router.get("/observations")
def list_obs(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.scalars(select(Observation).where(Observation.patient_id == access.patient_id)
                      .order_by(Observation.observed_at.desc()).limit(200))
    return [serialize_obs(o) for o in rows]


@router.post("/observations", status_code=201)
def add_obs(body: ObservationIn, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    o = Observation(patient_id=access.patient_id, summary_text=body.summary_text.strip(), label=body.label, source="caregiver",
                    observed_at=ensure_utc(body.observed_at) if body.observed_at else utcnow(), created_by=access.actor.id)
    db.add(o)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="observation.create",
          target_type="observation", target_id=o.id)
    db.commit()
    return serialize_obs(o)


@router.delete("/observations/{obs_id}", status_code=204)
def delete_obs(obs_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    o = db.get(Observation, obs_id)
    if o is None or o.patient_id != access.patient_id:
        raise NotFound("observation")
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="observation.delete",
          target_type="observation", target_id=o.id)
    db.delete(o)
    db.commit()


@router.get("/audit-log")
def audit_log(limit: int = 100, access: PatientAccess = Depends(require_patient("admin")), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    from aunim.audit.models import AuditLog

    rows = db.scalars(select(AuditLog).where(AuditLog.patient_id == access.patient_id).order_by(AuditLog.at.desc()).limit(min(limit, 500)))
    return [{"action": a.action, "actor_kind": a.actor_kind, "actor_id": a.actor_id, "target_type": a.target_type,
             "target_id": a.target_id, "diff": a.diff, "at": a.at.isoformat()} for a in rows]
