from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.core.authz import Actor, current_caregiver
from aunim.core.clock import utcnow
from aunim.core.db import get_db
from aunim.notifications import service
from aunim.notifications.models import Notification
from aunim.sos import service as sos_service

router = APIRouter(prefix="/v1/notifications", tags=["notifications"])


@router.get("/inbox")
def inbox(limit: int = 50, unread_only: bool = False, actor: Actor = Depends(current_caregiver),
          db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    q = select(Notification).where(Notification.caregiver_id == actor.id).order_by(Notification.created_at.desc()).limit(min(limit, 200))
    if unread_only:
        q = q.where(Notification.read_at.is_(None))
    return [service.serialize(n) for n in db.scalars(q)]


class Receipts(BaseModel):
    ids: list[str] = Field(max_length=200)


@router.post("/receipts")
def receipts(body: Receipts, actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, int]:
    """Called by the caregiver app once notifications are on screen; this is what makes them `delivered`."""
    rows = service.mark_delivered(db, actor.id, body.ids)
    for n in rows:
        if n.kind == "sos" and n.ref_id:
            sos_service.refresh_status(db, n.ref_id)
    db.commit()
    return {"delivered": len(rows)}


@router.post("/read")
def mark_read(body: Receipts, actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, int]:
    rows = service.mark_delivered(db, actor.id, body.ids)
    for n in rows:
        n.read_at = n.read_at or utcnow()
        if n.kind == "sos" and n.ref_id:
            sos_service.refresh_status(db, n.ref_id)
    db.commit()
    return {"read": len(rows)}
