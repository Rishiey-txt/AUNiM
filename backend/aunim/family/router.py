from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.audit.service import audit, diff_fields, record_change
from aunim.core.profile_validation import PhoneNumber
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.clock import utcnow
from aunim.core.db import get_db
from aunim.core.errors import NotFound
from aunim.family.models import FamilyMember
from aunim.media.service import describe_id

router = APIRouter(prefix="/v1/patients/{patient_id}/family-members", tags=["family"])


class FamilyIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    relationship: str = Field(min_length=1, max_length=64)
    aliases: list[str] = Field(default_factory=list, max_length=12)
    pronunciation_hint: str | None = Field(default=None, max_length=120)
    phone: PhoneNumber | None = None
    photo_media_id: str | None = None
    notes: str | None = Field(default=None, max_length=4000)
    is_quick_call: bool = False


class FamilyPatch(BaseModel):
    name: str | None = Field(default=None, max_length=120)
    relationship: str | None = Field(default=None, max_length=64)
    aliases: list[str] | None = None
    pronunciation_hint: str | None = None
    phone: PhoneNumber | None = None
    photo_media_id: str | None = None
    notes: str | None = None
    is_quick_call: bool | None = None


def serialize_family(db: Session, f: FamilyMember) -> dict[str, Any]:
    return {
        "id": f.id, "name": f.name, "relationship": f.relationship, "aliases": f.aliases or [],
        "pronunciation_hint": f.pronunciation_hint, "phone": f.phone, "photo": describe_id(db, f.photo_media_id),
        "notes": f.notes, "is_quick_call": f.is_quick_call, "source": f.source, "verification": f.verification,
        "archived": f.archived_at is not None, "updated_at": f.updated_at.isoformat(),
    }


def _get(db: Session, patient_id: str, member_id: str) -> FamilyMember:
    f = db.get(FamilyMember, member_id)
    if f is None or f.patient_id != patient_id:
        raise NotFound("family member")
    return f


@router.get("")
def list_family(include_archived: bool = False, access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    q = select(FamilyMember).where(FamilyMember.patient_id == access.patient_id).order_by(FamilyMember.name)
    if not include_archived or access.role == "device":
        q = q.where(FamilyMember.archived_at.is_(None))
    return [serialize_family(db, f) for f in db.scalars(q)]


@router.post("", status_code=201)
def create_family(body: FamilyIn, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    f = FamilyMember(patient_id=access.patient_id, created_by=access.actor.id, source="caregiver", verification="verified",
                     **body.model_dump())
    db.add(f)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="family.create",
          target_type="family_member", target_id=f.id)
    record_change(db, access.patient_id, "family_member", f.id)
    db.commit()
    return serialize_family(db, f)


@router.patch("/{member_id}")
def update_family(member_id: str, body: FamilyPatch, access: PatientAccess = Depends(require_patient("write")),
                  db: Session = Depends(get_db)) -> dict[str, Any]:
    f = _get(db, access.patient_id, member_id)
    changes = body.model_dump(exclude_unset=True)
    before = {k: getattr(f, k) for k in changes}
    for k, v in changes.items():
        setattr(f, k, v)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="family.update",
          target_type="family_member", target_id=f.id, diff=diff_fields(before, changes))
    record_change(db, access.patient_id, "family_member", f.id)
    db.commit()
    return serialize_family(db, f)


@router.post("/{member_id}/archive")
def archive_family(member_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> dict[str, Any]:
    f = _get(db, access.patient_id, member_id)
    f.archived_at = utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="family.archive",
          target_type="family_member", target_id=f.id)
    record_change(db, access.patient_id, "family_member", f.id, "delete")
    db.commit()
    return serialize_family(db, f)


@router.delete("/{member_id}", status_code=204)
def delete_family(member_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    f = _get(db, access.patient_id, member_id)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="family.delete",
          target_type="family_member", target_id=f.id)
    record_change(db, access.patient_id, "family_member", f.id, "delete")
    db.delete(f)
    db.commit()
