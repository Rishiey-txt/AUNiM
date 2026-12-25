from __future__ import annotations

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.audit.service import audit
from aunim.core.authz import PatientAccess, require_patient
from aunim.core.db import get_db
from aunim.core.errors import AppError, Forbidden, NotFound
from aunim.core.security import sign_path, verify_signed_path
from aunim.media import service
from aunim.media.models import Media

router = APIRouter(tags=["media"])


class UploadRequest(BaseModel):
    kind: str = Field(pattern="^(photo|audio|video)$")
    mime: str
    bytes: int = Field(gt=0)
    filename: str | None = Field(default=None, max_length=255)
    recorded_by_family_member_id: str | None = None
    consent_ref: str | None = Field(default=None, max_length=255)


@router.post("/v1/patients/{patient_id}/media/upload-url", status_code=201)
def create_upload(
    body: UploadRequest,
    access: PatientAccess = Depends(require_patient("write")),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    service.validate_declared(body.kind, body.mime, body.bytes)
    if body.kind == "audio" and body.recorded_by_family_member_id and not body.consent_ref:
        raise AppError("Family voice recordings need a consent reference", code="consent_required")
    media = Media(
        patient_id=access.patient_id,
        kind=body.kind,
        mime=body.mime.lower(),
        bytes=body.bytes,
        original_filename=body.filename,
        recorded_by_family_member_id=body.recorded_by_family_member_id,
        consent_ref=body.consent_ref,
        created_by=access.actor.id,
    )
    db.add(media)
    db.flush()
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id,
          action="media.create", target_type="media", target_id=media.id, diff={"kind": body.kind})
    db.commit()
    return {"media_id": media.id, "upload_path": sign_path(f"/v1/media/{media.id}/upload", 900), "method": "PUT"}


@router.put("/v1/media/{media_id}/upload")
async def upload(media_id: str, request: Request, exp: int = Query(...), sig: str = Query(...),
                 db: Session = Depends(get_db)) -> dict[str, object]:
    if not verify_signed_path(f"/v1/media/{media_id}/upload", exp, sig):
        raise Forbidden("Upload link expired or invalid", code="bad_signature")
    media = db.get(Media, media_id)
    if media is None:
        raise NotFound("media")
    limit = service.limit_for(media.kind)
    chunks: list[bytes] = []
    total = 0
    async for chunk in request.stream():
        total += len(chunk)
        if total > limit:
            raise AppError("File too large", code="too_large")
        chunks.append(chunk)
    service.store_upload(db, media, b"".join(chunks))
    return service.describe(media) or {}


@router.get("/v1/media/{media_id}/{rendition}")
def download(media_id: str, rendition: str, exp: int = Query(...), sig: str = Query(...),
             db: Session = Depends(get_db)) -> FileResponse:
    if rendition not in {"original", "thumb", "poster"}:
        raise NotFound("rendition")
    if not verify_signed_path(f"/v1/media/{media_id}/{rendition}", exp, sig):
        raise Forbidden("Link expired", code="bad_signature")
    media = db.get(Media, media_id)
    if media is None or media.status != "ready":
        raise NotFound("media")
    key = {"original": media.storage_key, "thumb": media.thumb_key, "poster": media.poster_key}[rendition]
    if not key:
        raise NotFound("rendition")
    mime = "image/jpeg" if rendition != "original" else media.mime
    return FileResponse(service.path_for(key), media_type=mime, headers={"Cache-Control": "private, max-age=3600"})


@router.get("/v1/patients/{patient_id}/media")
def list_media(kind: str | None = None, access: PatientAccess = Depends(require_patient("read")),
               db: Session = Depends(get_db)) -> list[dict[str, object]]:
    q = select(Media).where(Media.patient_id == access.patient_id, Media.status == "ready").order_by(Media.created_at.desc())
    if kind:
        q = q.where(Media.kind == kind)
    return [d for m in db.scalars(q) if (d := service.describe(m))]


@router.delete("/v1/patients/{patient_id}/media/{media_id}", status_code=204)
def delete_media(media_id: str, access: PatientAccess = Depends(require_patient("write")),
                 db: Session = Depends(get_db)) -> None:
    media = db.get(Media, media_id)
    if media is None or media.patient_id != access.patient_id:
        raise NotFound("media")
    service.delete_files(media)
    audit(db, actor_id=access.actor.id, actor_kind="caregiver", patient_id=access.patient_id,
          action="media.delete", target_type="media", target_id=media.id)
    db.delete(media)
    db.commit()
