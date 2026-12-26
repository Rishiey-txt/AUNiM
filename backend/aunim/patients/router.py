from __future__ import annotations

from datetime import date, timedelta
from typing import Any
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from aunim.audit.service import audit, diff_fields, record_change
from aunim.auth.models import Caregiver, User
from aunim.core.profile_validation import BirthDate, BirthYear
from aunim.core.authz import (
    Actor,
    PatientAccess,
    current_actor,
    current_caregiver,
    current_device,
    require_patient,
)
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.db import get_db
from aunim.core.errors import AppError, Conflict, Forbidden, NotFound
from aunim.core.security import hash_password, hash_token, new_opaque_token, verify_password
from aunim.media.service import describe_id
from aunim.patients.models import CaregiverInvite, CaregiverPatientLink, Patient

router = APIRouter(tags=["patients"])

from aunim.languages import CONVERSATION_LANGUAGES

LANGS = CONVERSATION_LANGUAGES | {"mirror"}
DEFAULT_SOS_POLICY = {"escalate_after_min": 2, "max_escalations": 3, "confirm_mode": "hold", "hold_ms": 1500,
                      "location_enabled": False}


def _valid_tz(tz: str) -> str:
    try:
        ZoneInfo(tz)
    except (ZoneInfoNotFoundError, ValueError) as exc:
        raise ValueError("timezone must be a valid IANA zone, e.g. Asia/Kolkata") from exc
    return tz


class PatientIn(BaseModel):
    display_name: str = Field(min_length=1, max_length=120)
    preferred_name: str | None = Field(default=None, max_length=120)
    birth_year: BirthYear | None = None
    date_of_birth: BirthDate | None = None
    timezone: str = "Asia/Kolkata"
    reply_language: str = "mirror"
    speech_rate: str = Field(default="slow", pattern="^(slow|normal)$")
    voice: str = "female_ta"
    about: str | None = Field(default=None, max_length=4000)
    health_notes: str | None = Field(default=None, max_length=4000)
    relationship: str | None = Field(default=None, max_length=64)
    orientation_times: list[str] = Field(default_factory=lambda: ["08:00", "13:00", "18:00"])

    @field_validator("timezone")
    @classmethod
    def _tz(cls, v: str) -> str:
        return _valid_tz(v)

    @field_validator("reply_language")
    @classmethod
    def _lang(cls, v: str) -> str:
        if v not in LANGS:
            raise ValueError("Unsupported reply language")
        return v


class PatientPatch(BaseModel):
    display_name: str | None = Field(default=None, max_length=120)
    preferred_name: str | None = Field(default=None, max_length=120)
    birth_year: BirthYear | None = None
    date_of_birth: BirthDate | None = None
    timezone: str | None = None
    reply_language: str | None = None
    speech_rate: str | None = Field(default=None, pattern="^(slow|normal)$")
    voice: str | None = None
    about: str | None = Field(default=None, max_length=4000)
    health_notes: str | None = Field(default=None, max_length=4000)
    photo_media_id: str | None = None
    accessibility: dict[str, Any] | None = None
    sos_policy: dict[str, Any] | None = None
    orientation_times: list[str] | None = None

    @field_validator("timezone")
    @classmethod
    def _tz(cls, v: str | None) -> str | None:
        return _valid_tz(v) if v else v

    @field_validator("reply_language")
    @classmethod
    def _lang(cls, v: str | None) -> str | None:
        if v is not None and v not in LANGS:
            raise ValueError("Unsupported reply language")
        return v


def serialize_patient(db: Session, p: Patient, role: str | None = None) -> dict[str, Any]:
    return {
        "id": p.id,
        "display_name": p.display_name,
        "preferred_name": p.preferred_name,
        "birth_year": p.birth_year,
        "date_of_birth": p.date_of_birth,
        "age": (utcnow().year - p.birth_year) if p.birth_year else None,
        "timezone": p.timezone,
        "reply_language": p.reply_language,
        "speech_rate": p.speech_rate,
        "voice": p.voice,
        "about": p.about,
        "health_notes": p.health_notes,
        "accessibility": p.accessibility or {},
        "sos_policy": {**DEFAULT_SOS_POLICY, **(p.sos_policy or {})},
        "orientation_times": p.orientation_times or [],
        "photo": describe_id(db, p.photo_media_id),
        "has_settings_pin": p.settings_pin_hash is not None,
        "role": role,
        "updated_at": p.updated_at.isoformat(),
    }


@router.post("/v1/patients", status_code=201)
def create_patient(body: PatientIn, actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, Any]:
    data = body.model_dump(exclude={"relationship"})
    if data.get("date_of_birth"):
        data["birth_year"] = date.fromisoformat(data["date_of_birth"]).year
    patient = Patient(**data, sos_policy=dict(DEFAULT_SOS_POLICY))
    db.add(patient)
    db.flush()
    db.add(CaregiverPatientLink(caregiver_id=actor.id, patient_id=patient.id, role="admin",
                                relationship=body.relationship, accepted_at=utcnow()))
    audit(db, actor_id=actor.id, actor_kind="caregiver", patient_id=patient.id, action="patient.create",
          target_type="patient", target_id=patient.id)
    record_change(db, patient.id, "patient", patient.id)
    db.commit()
    return serialize_patient(db, patient, "admin")


@router.get("/v1/patients")
def list_patients(actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.execute(
        select(Patient, CaregiverPatientLink.role)
        .join(CaregiverPatientLink, CaregiverPatientLink.patient_id == Patient.id)
        .where(CaregiverPatientLink.caregiver_id == actor.id, CaregiverPatientLink.revoked_at.is_(None),
               CaregiverPatientLink.accepted_at.is_not(None))
        .order_by(Patient.display_name)
    ).all()
    return [serialize_patient(db, p, role) for p, role in rows]


@router.get("/v1/patients/{patient_id}")
def get_patient(access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                db: Session = Depends(get_db)) -> dict[str, Any]:
    p = db.get(Patient, access.patient_id)
    assert p
    return serialize_patient(db, p, access.role)


@router.patch("/v1/patients/{patient_id}")
def update_patient(body: PatientPatch, access: PatientAccess = Depends(require_patient("write")),
                   db: Session = Depends(get_db)) -> dict[str, Any]:
    p = db.get(Patient, access.patient_id)
    assert p
    changes = body.model_dump(exclude_unset=True)
    if changes.get("date_of_birth"):
        changes["birth_year"] = date.fromisoformat(changes["date_of_birth"]).year
    if "sos_policy" in changes and changes["sos_policy"] is not None:
        changes["sos_policy"] = {**DEFAULT_SOS_POLICY, **(p.sos_policy or {}), **changes["sos_policy"]}
    before = {k: getattr(p, k) for k in changes}
    for k, v in changes.items():
        setattr(p, k, v)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=p.id, action="patient.update",
          target_type="patient", target_id=p.id, diff=diff_fields(before, changes))
    record_change(db, p.id, "patient", p.id)
    db.commit()
    return serialize_patient(db, p, access.role)


class PinIn(BaseModel):
    pin: str = Field(pattern=r"^\d{4,8}$")


@router.put("/v1/patients/{patient_id}/settings-pin", status_code=204)
def set_pin(body: PinIn, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    p = db.get(Patient, access.patient_id)
    assert p
    p.settings_pin_hash = hash_password(body.pin)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=p.id, action="patient.set_pin",
          target_type="patient", target_id=p.id)
    record_change(db, p.id, "patient", p.id)
    db.commit()


@router.post("/v1/device/settings-pin/verify")
def verify_pin(body: PinIn, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, bool]:
    p = db.get(Patient, actor.patient_id)
    if p is None or p.settings_pin_hash is None:
        return {"ok": False}
    return {"ok": verify_password(p.settings_pin_hash, body.pin)}


# --- caregivers & invites (T1.4) ---------------------------------------------------------------------------


@router.get("/v1/patients/{patient_id}/caregivers")
def list_caregivers(access: PatientAccess = Depends(require_patient("read")), db: Session = Depends(get_db)) -> dict[str, Any]:
    rows = db.execute(
        select(CaregiverPatientLink, Caregiver, User)
        .join(Caregiver, Caregiver.id == CaregiverPatientLink.caregiver_id)
        .join(User, User.id == Caregiver.user_id)
        .where(CaregiverPatientLink.patient_id == access.patient_id, CaregiverPatientLink.revoked_at.is_(None))
    ).all()
    invites = db.scalars(
        select(CaregiverInvite).where(CaregiverInvite.patient_id == access.patient_id,
                                      CaregiverInvite.accepted_at.is_(None), CaregiverInvite.expires_at > utcnow())
    ).all()
    return {
        "caregivers": [
            {"link_id": link.id, "caregiver_id": cg.id, "display_name": cg.display_name, "email": user.email,
             "phone": user.phone, "role": link.role, "relationship": link.relationship,
             "is_me": cg.id == access.actor.id}
            for link, cg, user in rows
        ],
        "pending_invites": [
            {"id": i.id, "role": i.role, "email": i.email, "expires_at": i.expires_at.isoformat()} for i in invites
        ],
    }


class InviteIn(BaseModel):
    role: str = Field(pattern="^(admin|editor|viewer)$")
    email: str | None = Field(default=None, max_length=320)


@router.post("/v1/patients/{patient_id}/caregivers/invite", status_code=201)
def invite(body: InviteIn, access: PatientAccess = Depends(require_patient("admin")), db: Session = Depends(get_db)) -> dict[str, Any]:
    code = new_opaque_token("inv")
    inv = CaregiverInvite(patient_id=access.patient_id, code_hash=hash_token(code), role=body.role, email=body.email,
                          created_by=access.actor.id, expires_at=utcnow() + timedelta(days=get_settings().invite_days))
    db.add(inv)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="caregiver.invite",
          target_type="invite", target_id=inv.id, diff={"role": body.role})
    db.commit()
    return {"id": inv.id, "code": code, "role": inv.role, "expires_at": inv.expires_at.isoformat()}


class AcceptIn(BaseModel):
    code: str
    relationship: str | None = Field(default=None, max_length=64)


@router.post("/v1/invites/accept")
def accept_invite(body: AcceptIn, actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, Any]:
    inv = db.scalar(select(CaregiverInvite).where(CaregiverInvite.code_hash == hash_token(body.code.strip())))
    if inv is None or inv.accepted_at is not None or inv.expires_at < utcnow():
        raise AppError("This invite code is invalid or has expired", code="invite_invalid")
    existing = db.scalar(select(CaregiverPatientLink).where(CaregiverPatientLink.caregiver_id == actor.id,
                                                            CaregiverPatientLink.patient_id == inv.patient_id))
    if existing and existing.revoked_at is None:
        raise Conflict("You already care for this patient", code="already_linked")
    if existing:
        existing.revoked_at, existing.role, existing.accepted_at = None, inv.role, utcnow()
        existing.relationship = body.relationship
    else:
        db.add(CaregiverPatientLink(caregiver_id=actor.id, patient_id=inv.patient_id, role=inv.role,
                                    relationship=body.relationship, invited_by=inv.created_by, accepted_at=utcnow()))
    inv.accepted_at, inv.accepted_by = utcnow(), actor.id
    audit(db, actor_id=actor.id, actor_kind="caregiver", patient_id=inv.patient_id, action="caregiver.accept",
          target_type="invite", target_id=inv.id)
    db.commit()
    p = db.get(Patient, inv.patient_id)
    assert p
    return serialize_patient(db, p, inv.role)


def _admin_count(db: Session, patient_id: str) -> int:
    return db.scalar(
        select(func.count()).select_from(CaregiverPatientLink).where(
            CaregiverPatientLink.patient_id == patient_id, CaregiverPatientLink.role == "admin",
            CaregiverPatientLink.revoked_at.is_(None))
    ) or 0


class LinkPatch(BaseModel):
    role: str = Field(pattern="^(admin|editor|viewer)$")


@router.patch("/v1/patients/{patient_id}/caregivers/{link_id}")
def update_link(link_id: str, body: LinkPatch, access: PatientAccess = Depends(require_patient("admin")),
                db: Session = Depends(get_db)) -> dict[str, str]:
    link = db.get(CaregiverPatientLink, link_id)
    if link is None or link.patient_id != access.patient_id or link.revoked_at:
        raise NotFound("link")
    if link.role == "admin" and body.role != "admin" and _admin_count(db, access.patient_id) <= 1:
        raise Forbidden("A patient must keep at least one admin", code="last_admin")
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="caregiver.role",
          target_type="link", target_id=link.id, diff={"role": {"from": link.role, "to": body.role}})
    link.role = body.role
    db.commit()
    return {"link_id": link.id, "role": link.role}


@router.delete("/v1/patients/{patient_id}/caregivers/{link_id}", status_code=204)
def remove_link(link_id: str, access: PatientAccess = Depends(require_patient("admin")), db: Session = Depends(get_db)) -> None:
    link = db.get(CaregiverPatientLink, link_id)
    if link is None or link.patient_id != access.patient_id or link.revoked_at:
        raise NotFound("link")
    if link.role == "admin" and _admin_count(db, access.patient_id) <= 1:
        raise Forbidden("The last admin cannot be removed", code="last_admin")
    link.revoked_at = utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="caregiver.remove",
          target_type="link", target_id=link.id)
    db.commit()


@router.get("/v1/whoami")
def whoami(actor: Actor = Depends(current_actor)) -> dict[str, Any]:
    return {"kind": actor.kind, "id": actor.id, "patient_id": actor.patient_id}
