from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.ai_gateway import vision
from aunim.audit.service import audit, diff_fields, record_change
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.clock import utcnow
from aunim.core.db import get_db
from aunim.core.errors import AppError, NotFound
from aunim.family.models import FamilyMember
from aunim.media.models import Media
from aunim.memories import service
from aunim.memories.models import CATEGORIES, AIDraft, Memory, MemoryMedia

router = APIRouter(prefix="/v1/patients/{patient_id}", tags=["memories"])


class MediaRef(BaseModel):
    media_id: str
    role: str = Field(pattern="^(primary|supporting|narration)$")


class MemoryIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    story: str | None = Field(default=None, max_length=8000)
    category: str = "other"
    year_approx: int | None = Field(default=None, ge=1900, le=2100)
    year_from: int | None = Field(default=None, ge=1900, le=2100)
    year_to: int | None = Field(default=None, ge=1900, le=2100)
    place: str | None = Field(default=None, max_length=200)
    photo_description: str | None = Field(default=None, max_length=2000)
    pinned: bool = False
    safe_topic: bool = True
    nfc_tag_id: str | None = Field(default=None, max_length=64)
    people_ids: list[str] = Field(default_factory=list)
    tags: list[str] = Field(default_factory=list, max_length=30)
    media: list[MediaRef] = Field(default_factory=list, max_length=30)

    @field_validator("category")
    @classmethod
    def _cat(cls, v: str) -> str:
        if v not in CATEGORIES:
            raise ValueError(f"category must be one of {', '.join(CATEGORIES)}")
        return v


class MemoryPatch(BaseModel):
    title: str | None = Field(default=None, max_length=200)
    story: str | None = Field(default=None, max_length=8000)
    category: str | None = None
    year_approx: int | None = None
    year_from: int | None = None
    year_to: int | None = None
    place: str | None = None
    photo_description: str | None = None
    pinned: bool | None = None
    safe_topic: bool | None = None
    nfc_tag_id: str | None = None
    people_ids: list[str] | None = None
    tags: list[str] | None = None
    media: list[MediaRef] | None = None


def _get(db: Session, patient_id: str, memory_id: str) -> Memory:
    m = db.get(Memory, memory_id)
    if m is None or m.patient_id != patient_id:
        raise NotFound("memory")
    return m


def _check_refs(db: Session, patient_id: str, people_ids: list[str] | None, media: list[MediaRef] | None) -> None:
    for pid in people_ids or []:
        f = db.get(FamilyMember, pid)
        if f is None or f.patient_id != patient_id:
            raise AppError("Unknown family member", code="bad_reference")
    for ref in media or []:
        med = db.get(Media, ref.media_id)
        if med is None or med.patient_id != patient_id or med.status != "ready":
            raise AppError("Media not found or not uploaded", code="bad_reference")
        if ref.role == "narration" and med.kind != "audio":
            raise AppError("Narration must be an audio file", code="bad_reference")


@router.get("/memories")
def list_memories(q: str | None = None, category: str | None = None, include_archived: bool = False,
                  access: PatientAccess = Depends(require_patient("read", allow_device=True)),
                  db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    if access.role == "device":
        rows = service.patient_visible(db, access.patient_id)
    elif q:
        rows = [m for m, _, _ in service.retrieve(db, access.patient_id, q, limit=50)]
    else:
        query = select(Memory).where(Memory.patient_id == access.patient_id).order_by(Memory.updated_at.desc())
        if not include_archived:
            query = query.where(Memory.archived_at.is_(None))
        rows = list(db.scalars(query))
    if category:
        rows = [m for m in rows if m.category == category]
    return [service.serialize_memory(db, m) for m in rows]


@router.get("/memories/{memory_id}")
def get_memory(memory_id: str, access: PatientAccess = Depends(require_patient("read", allow_device=True)),
               db: Session = Depends(get_db)) -> dict[str, Any]:
    m = _get(db, access.patient_id, memory_id)
    if access.role == "device" and (m.verification != "verified" or m.archived_at):
        raise NotFound("memory")
    return service.serialize_memory(db, m)


@router.post("/memories", status_code=201)
def create_memory(body: MemoryIn, access: PatientAccess = Depends(require_patient("write")),
                  db: Session = Depends(get_db)) -> dict[str, Any]:
    _check_refs(db, access.patient_id, body.people_ids, body.media)
    data = body.model_dump(exclude={"people_ids", "tags", "media"})
    # Caregiver-entered content is verified at creation (T3.1); the caregiver is the approver of record.
    m = Memory(patient_id=access.patient_id, created_by=access.actor.id, source="caregiver", verification="verified",
               approved_by=access.actor.id, approved_at=utcnow(),
               photo_description_source="caregiver" if body.photo_description else None, **data)
    db.add(m)
    db.flush()
    service.set_people(db, m.id, body.people_ids)
    service.set_tags(db, m.id, body.tags)
    service.set_media(db, m.id, [(r.media_id, r.role) for r in body.media])
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="memory.create",
          target_type="memory", target_id=m.id)
    record_change(db, access.patient_id, "memory", m.id)
    db.commit()
    return service.serialize_memory(db, m)


@router.patch("/memories/{memory_id}")
def update_memory(memory_id: str, body: MemoryPatch, access: PatientAccess = Depends(require_patient("write")),
                  db: Session = Depends(get_db)) -> dict[str, Any]:
    m = _get(db, access.patient_id, memory_id)
    _check_refs(db, access.patient_id, body.people_ids, body.media)
    changes = body.model_dump(exclude_unset=True, exclude={"people_ids", "tags", "media"})
    if "category" in changes and changes["category"] not in CATEGORIES:
        raise AppError("Invalid category", code="validation_error")
    before = {k: getattr(m, k) for k in changes}
    for k, v in changes.items():
        setattr(m, k, v)
    if "photo_description" in changes:
        # A caregiver edit (even of an approved AI draft) makes the caregiver the source (T3.3 #3).
        m.photo_description_source = "caregiver" if changes["photo_description"] else None
    if body.people_ids is not None:
        service.set_people(db, m.id, body.people_ids)
    if body.tags is not None:
        service.set_tags(db, m.id, body.tags)
    if body.media is not None:
        service.set_media(db, m.id, [(r.media_id, r.role) for r in body.media])
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="memory.update",
          target_type="memory", target_id=m.id, diff=diff_fields(before, changes))
    record_change(db, access.patient_id, "memory", m.id)
    db.commit()
    return service.serialize_memory(db, m)


@router.post("/memories/{memory_id}/approve")
def approve_memory(memory_id: str, access: PatientAccess = Depends(require_patient("write")),
                   db: Session = Depends(get_db)) -> dict[str, Any]:
    m = _get(db, access.patient_id, memory_id)
    m.verification, m.approved_by, m.approved_at = "verified", access.actor.id, utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="memory.approve",
          target_type="memory", target_id=m.id)
    record_change(db, access.patient_id, "memory", m.id)
    db.commit()
    return service.serialize_memory(db, m)


@router.post("/memories/{memory_id}/archive")
def archive_memory(memory_id: str, access: PatientAccess = Depends(require_patient("write")),
                   db: Session = Depends(get_db)) -> dict[str, Any]:
    m = _get(db, access.patient_id, memory_id)
    m.archived_at = None if m.archived_at else utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id,
          action="memory.archive" if m.archived_at else "memory.unarchive", target_type="memory", target_id=m.id)
    record_change(db, access.patient_id, "memory", m.id, "delete" if m.archived_at else "upsert")
    db.commit()
    return service.serialize_memory(db, m)


@router.delete("/memories/{memory_id}", status_code=204)
def delete_memory(memory_id: str, access: PatientAccess = Depends(require_patient("write")), db: Session = Depends(get_db)) -> None:
    m = _get(db, access.patient_id, memory_id)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="memory.delete",
          target_type="memory", target_id=m.id)
    record_change(db, access.patient_id, "memory", m.id, "delete")
    db.delete(m)
    db.commit()


# --- AI drafts (INV-10) ----------------------------------------------------------------------------------------


def serialize_draft(d: AIDraft) -> dict[str, Any]:
    return {"id": d.id, "target_type": d.target_type, "target_id": d.target_id, "kind": d.kind, "content": d.content,
            "model_info": d.model_info, "status": d.status, "label": "AI draft — needs review" if d.status == "pending" else d.status,
            "reviewed_by": d.reviewed_by, "reviewed_at": d.reviewed_at.isoformat() if d.reviewed_at else None,
            "created_at": d.created_at.isoformat()}


@router.post("/memories/{memory_id}/suggest-description", status_code=201)
def suggest_description(memory_id: str, access: PatientAccess = Depends(require_patient("write")),
                        db: Session = Depends(get_db)) -> dict[str, Any]:
    m = _get(db, access.patient_id, memory_id)
    media_id = db.scalar(select(MemoryMedia.media_id).join(Media, Media.id == MemoryMedia.media_id)
                         .where(MemoryMedia.memory_id == m.id, Media.kind == "photo")
                         .order_by(MemoryMedia.role != "primary"))
    if media_id is None:
        raise AppError("Add a photo to this memory first", code="no_photo")
    media = db.get(Media, media_id)
    assert media and media.storage_key
    text, model_info = vision.describe_photo(media.storage_key)
    draft = AIDraft(patient_id=access.patient_id, target_type="memory", target_id=m.id, kind="photo_description",
                    content={"text": text, "media_id": media_id}, model_info=model_info, status="pending")
    db.add(draft)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="ai_draft.create",
          target_type="ai_draft", target_id=draft.id)
    db.commit()
    return serialize_draft(draft)


@router.get("/ai-drafts")
def list_drafts(status: str | None = "pending", access: PatientAccess = Depends(require_patient("read")),
                db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    q = select(AIDraft).where(AIDraft.patient_id == access.patient_id).order_by(AIDraft.created_at.desc())
    if status:
        q = q.where(AIDraft.status == status)
    return [serialize_draft(d) for d in db.scalars(q)]


class DraftDecision(BaseModel):
    edited_text: str | None = Field(default=None, max_length=2000)


@router.post("/ai-drafts/{draft_id}/approve")
def approve_draft(draft_id: str, body: DraftDecision, access: PatientAccess = Depends(require_patient("write")),
                  db: Session = Depends(get_db)) -> dict[str, Any]:
    d = db.get(AIDraft, draft_id)
    if d is None or d.patient_id != access.patient_id or d.status != "pending":
        raise NotFound("draft")
    m = _get(db, access.patient_id, d.target_id)
    edited = body.edited_text is not None and body.edited_text.strip() != str(d.content.get("text", "")).strip()
    if d.kind == "translation":
        if m.story != d.content.get("original"):
            raise AppError("The original story changed. Generate a fresh translation.", code="stale_translation")
        # Preserve the original in the reviewed draft for comparison and recovery.
        m.story = (body.edited_text if edited else d.content.get("text")) or None
    else:
        m.photo_description = (body.edited_text if edited else d.content.get("text")) or None
        m.photo_description_source = "caregiver" if edited else "ai_approved"
    d.status, d.reviewed_by, d.reviewed_at = "approved", access.actor.id, utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="ai_draft.approve",
          target_type="ai_draft", target_id=d.id, diff={"edited": edited})
    record_change(db, access.patient_id, "memory", m.id)
    db.commit()
    return serialize_draft(d)


@router.post("/ai-drafts/{draft_id}/reject")
def reject_draft(draft_id: str, access: PatientAccess = Depends(require_patient("write")),
                 db: Session = Depends(get_db)) -> dict[str, Any]:
    d = db.get(AIDraft, draft_id)
    if d is None or d.patient_id != access.patient_id or d.status != "pending":
        raise NotFound("draft")
    d.status, d.reviewed_by, d.reviewed_at = "rejected", access.actor.id, utcnow()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id, action="ai_draft.reject",
          target_type="ai_draft", target_id=d.id)
    db.commit()
    return serialize_draft(d)


class TranslationIn(BaseModel):
    target_language: str = Field(pattern="^(bn|gu|hi|kn|ml|mr|od|pa|ta|te|en)-IN$")


@router.post("/memories/{memory_id}/translate")
def translate_memory(memory_id: str, body: TranslationIn,
                     access: PatientAccess = Depends(require_patient("write")),
                     db: Session = Depends(get_db)):
    import httpx
    from aunim.core.config import get_settings
    from aunim.system import runtime
    m = _get(db, access.patient_id, memory_id)
    if not m.story:
        raise AppError("Add a story before translating", code="missing_story")
    settings = get_settings()
    try:
        response = httpx.post(f"{settings.sarvam_base_url.rstrip('/')}/translate",
            headers={"api-subscription-key": runtime.effective(settings.sarvam_api_key)},
            json={"input": m.story, "source_language_code": "auto",
                  "target_language_code": body.target_language, "model": "mayura:v1"}, timeout=20)
        response.raise_for_status()
        text = response.json()["translated_text"]
        if not isinstance(text, str) or not text.strip():
            raise ValueError("empty translation")
    except (httpx.HTTPError, ValueError, KeyError):
        raise AppError("Translation is unavailable. Your original story is saved.", code="translation_unavailable", status_code=503)
    draft = AIDraft(patient_id=access.patient_id, target_type="memory", target_id=m.id,
        kind="translation", content={"text": text, "original": m.story, "target_language": body.target_language},
        model_info={"provider": "sarvam", "model": "mayura:v1"})
    db.add(draft)
    db.commit()
    return serialize_draft(draft)
