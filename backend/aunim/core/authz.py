"""Actor resolution and patient-scoped authorisation (INV-06).

Every patient-scoped route depends on `require_patient(...)`. Unlinked caregivers get 404 (no existence leak),
linked caregivers without the needed permission get 403, and device credentials only ever reach their own patient.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from typing import Literal

from fastapi import Depends, Header, Path, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.auth.models import Caregiver, User
from aunim.core.clock import utcnow
from aunim.core.db import get_db
from aunim.core.errors import Forbidden, NotFound, Unauthorized
from aunim.core.config import get_settings
from aunim.core.security import decode_access_token, hash_token
from aunim.devices.models import Device
from aunim.patients.models import CaregiverPatientLink

Permission = Literal["read", "write", "admin"]
ROLE_PERMISSIONS: dict[str, set[str]] = {
    "admin": {"read", "write", "admin"},
    "editor": {"read", "write"},
    "viewer": {"read"},
}


@dataclass(frozen=True)
class Actor:
    kind: Literal["caregiver", "device"]
    id: str  # caregiver_id or device_id
    user_id: str | None = None
    patient_id: str | None = None  # set for devices

    @property
    def is_device(self) -> bool:
        return self.kind == "device"


@dataclass(frozen=True)
class PatientAccess:
    actor: Actor
    patient_id: str
    role: str  # admin | editor | viewer | device


def _bearer(authorization: str | None, token_q: str | None) -> str:
    if authorization and authorization.lower().startswith("bearer "):
        return authorization[7:].strip()
    if token_q:
        return token_q
    raise Unauthorized("Missing credentials", code="missing_credentials")


def resolve_actor(db: Session, token: str) -> Actor:
    if token.startswith("dev_"):
        device = db.scalar(select(Device).where(Device.credential_hash == hash_token(token)))
        if device is None:
            raise Unauthorized("Unknown device", code="invalid_device")
        if device.revoked_at is not None:
            raise Unauthorized("Device revoked", code="device_revoked")
        device.last_seen_at = utcnow()
        db.commit()
        return Actor(kind="device", id=device.id, patient_id=device.patient_id)
    claims = decode_access_token(token)
    user = db.get(User, claims["sub"])
    if user is None or user.disabled_at is not None:
        raise Unauthorized("Account disabled", code="account_disabled")
    if get_settings().email_verification_required and (
        user.email_verified_at is None or claims.get("ev") is not True
    ):
        raise Unauthorized("Verify your email before signing in.", code="email_unverified")
    caregiver = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
    if caregiver is None:
        raise Unauthorized("No caregiver profile", code="invalid_token")
    return Actor(kind="caregiver", id=caregiver.id, user_id=user.id)


def current_actor(
    authorization: str | None = Header(default=None),
    db: Session = Depends(get_db),
) -> Actor:
    return resolve_actor(db, _bearer(authorization, None))


def current_actor_query_ok(
    authorization: str | None = Header(default=None),
    access_token: str | None = Query(default=None),
    db: Session = Depends(get_db),
) -> Actor:
    return resolve_actor(db, _bearer(authorization, access_token))


def current_caregiver(actor: Actor = Depends(current_actor)) -> Actor:
    if actor.kind != "caregiver":
        raise Forbidden("Caregiver account required")
    return actor


def current_device(actor: Actor = Depends(current_actor)) -> Actor:
    if actor.kind != "device":
        raise Forbidden("Device credential required")
    return actor


def check_patient_access(db: Session, actor: Actor, patient_id: str, permission: Permission) -> PatientAccess:
    if actor.kind == "device":
        # Devices may only read their own patient's data; device writes go through sync/conversation routes.
        if actor.patient_id != patient_id:
            raise NotFound("Patient not found")
        if permission != "read":
            raise Forbidden("Devices cannot change caregiver-managed records")
        return PatientAccess(actor, patient_id, "device")
    link = db.scalar(
        select(CaregiverPatientLink).where(
            CaregiverPatientLink.caregiver_id == actor.id,
            CaregiverPatientLink.patient_id == patient_id,
            CaregiverPatientLink.revoked_at.is_(None),
            CaregiverPatientLink.accepted_at.is_not(None),
        )
    )
    if link is None:
        raise NotFound("Patient not found")
    if permission not in ROLE_PERMISSIONS.get(link.role, set()):
        raise Forbidden(f"Role '{link.role}' cannot perform this action")
    return PatientAccess(actor, patient_id, link.role)


def require_patient(permission: Permission = "read", allow_device: bool = False) -> Callable[..., PatientAccess]:
    def dep(
        patient_id: str = Path(...),
        actor: Actor = Depends(current_actor),
        db: Session = Depends(get_db),
    ) -> PatientAccess:
        if actor.kind == "device" and not allow_device:
            raise Forbidden("Caregiver account required")
        return check_patient_access(db, actor, patient_id, permission)

    return dep
