"""Device pairing, listing, revocation and reminder health (T1.5, T2.10)."""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.audit.service import audit
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.db import get_db
from aunim.core.errors import AppError, NotFound
from aunim.core.security import hash_token, new_opaque_token, numeric_code
from aunim.devices.models import Device, PairingCode
from aunim.patients.models import Patient

router = APIRouter(tags=["devices"])

HEALTH_KEYS = ("notifications_permission", "exact_alarm_permission", "full_screen_permission", "battery_optimisation_exempt",
               "microphone_permission")


def health_status(device: Device) -> dict[str, Any]:
    """Summarise reminder health into ok / warning / critical for the caregiver panel."""
    h = device.reminder_health or {}
    problems: list[str] = []
    if h.get("notifications_permission") is False:
        problems.append("notifications_off")
    if h.get("exact_alarm_permission") is False:
        problems.append("exact_alarms_off")
    if h.get("full_screen_permission") is False:
        problems.append("full_screen_off")
    if h.get("battery_optimisation_exempt") is False:
        problems.append("battery_optimised")
    if h.get("platform_limit"):
        problems.append(str(h["platform_limit"]))
    if device.last_sync_at and utcnow() - device.last_sync_at > timedelta(hours=24):
        problems.append("not_synced_24h")
    offset = abs(device.clock_offset_ms or 0)
    if offset > 120_000:
        problems.append("clock_skew")
    critical = {"notifications_off", "exact_alarms_off", "not_synced_24h", "web_reminders_only_while_open"}
    level = "critical" if any(p in critical for p in problems) else ("warning" if problems else "ok")
    if not h:
        level = "unknown"
    return {"level": level, "problems": problems, "details": h}


def serialize_device(d: Device) -> dict[str, Any]:
    return {
        "id": d.id,
        "name": d.name,
        "platform": d.platform,
        "model": d.model,
        "app_version": d.app_version,
        "created_at": d.created_at.isoformat(),
        "last_seen_at": d.last_seen_at.isoformat() if d.last_seen_at else None,
        "last_sync_at": d.last_sync_at.isoformat() if d.last_sync_at else None,
        "clock_offset_ms": d.clock_offset_ms,
        "online": bool(d.last_seen_at and utcnow() - d.last_seen_at < timedelta(minutes=5)),
        "revoked": d.revoked_at is not None,
        "revoked_at": d.revoked_at.isoformat() if d.revoked_at else None,
        "reminder_health": health_status(d),
    }


@router.post("/v1/patients/{patient_id}/devices/pairing-codes", status_code=201)
def create_pairing_code(access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    code = numeric_code(8)
    expires = utcnow() + timedelta(minutes=get_settings().pairing_code_minutes)
    db.add(PairingCode(code_hash=hash_token(code), patient_id=access.patient_id, created_by=access.actor.id, expires_at=expires))
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="device.pairing_code",
          target_type="pairing_code", target_id=None)
    db.commit()
    return {"code": code, "expires_at": expires.isoformat()}


class PairIn(BaseModel):
    code: str = Field(pattern=r"^\d{6,8}$")
    platform: str = Field(pattern="^(android|ios|bedside|web|macos|windows|linux)$")
    model: str | None = Field(default=None, max_length=120)
    app_version: str | None = Field(default=None, max_length=32)
    name: str | None = Field(default=None, max_length=120)


@router.post("/v1/devices/pair", status_code=201)
def pair(body: PairIn, db: Session = Depends(get_db)) -> dict[str, Any]:
    pc = db.scalar(select(PairingCode).where(PairingCode.code_hash == hash_token(body.code)))
    if pc is None or pc.used_at is not None or pc.expires_at < utcnow():
        raise AppError("This pairing code is invalid or has expired. Ask your caregiver for a new one.", code="pairing_invalid")
    token = new_opaque_token("dev")
    device = Device(patient_id=pc.patient_id, platform=body.platform, model=body.model, app_version=body.app_version,
                    name=body.name or f"{body.platform.capitalize()} device", credential_hash=hash_token(token),
                    last_seen_at=utcnow())
    db.add(device)
    db.flush()
    pc.used_at, pc.device_id = utcnow(), device.id
    audit(db, actor_id=device.id, actor_kind="device", patient_id=pc.patient_id, action="device.pair",
          target_type="device", target_id=device.id, diff={"platform": body.platform})
    db.commit()
    patient = db.get(Patient, pc.patient_id)
    assert patient
    return {"device_id": device.id, "device_token": token, "patient_id": patient.id,
            "patient_display_name": patient.display_name}


@router.get("/v1/patients/{patient_id}/devices")
def list_devices(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.scalars(select(Device).where(Device.patient_id == access.patient_id).order_by(Device.created_at.desc()))
    return [serialize_device(d) for d in rows]


class DevicePatch(BaseModel):
    name: str = Field(min_length=1, max_length=120)


@router.patch("/v1/patients/{patient_id}/devices/{device_id}")
def rename_device(device_id: str, body: DevicePatch, access: PatientAccess = Depends(require_patient("write")),
                  db: Session = Depends(get_db)) -> dict[str, Any]:
    d = db.get(Device, device_id)
    if d is None or d.patient_id != access.patient_id:
        raise NotFound("device")
    d.name = body.name
    db.commit()
    return serialize_device(d)


@router.post("/v1/patients/{patient_id}/devices/{device_id}/revoke")
def revoke(device_id: str, access: PatientAccess = Depends(require_patient("admin")), db: Session = Depends(get_db)) -> dict[str, Any]:
    d = db.get(Device, device_id)
    if d is None or d.patient_id != access.patient_id:
        raise NotFound("device")
    if d.revoked_at is None:
        d.revoked_at = utcnow()
        audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="device.revoke",
              target_type="device", target_id=d.id)
        db.commit()
    out = serialize_device(d)
    out["note"] = "The device wipes its local patient data the next time it connects."
    return out


@router.get("/v1/patients/{patient_id}/devices/{device_id}/reminder-health")
def reminder_health(device_id: str, access: PatientAccess = Depends(require_patient("read")),
                    db: Session = Depends(get_db)) -> dict[str, Any]:
    d = db.get(Device, device_id)
    if d is None or d.patient_id != access.patient_id:
        raise NotFound("device")
    return health_status(d)
