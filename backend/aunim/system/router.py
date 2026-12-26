"""First-run setup: lets the app supply a Sarvam API key instead of editing backend/.env by hand."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, Header
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from aunim.core.authz import Actor, _bearer, resolve_actor
from aunim.core.config import get_settings
from aunim.core.db import get_db
from aunim.core.errors import AppError, Forbidden, Unauthorized
from aunim.system import service

router = APIRouter(prefix="/v1/system", tags=["system"])


def _caregiver_if_present(authorization: str | None = Header(default=None), db: Session = Depends(get_db)) -> Actor | None:
    if not authorization:
        return None
    try:
        return resolve_actor(db, _bearer(authorization, None))
    except Unauthorized:
        return None


@router.get("/status")
def status() -> dict[str, Any]:
    return {"ai_configured": service.is_configured()}


class SarvamKeyIn(BaseModel):
    api_key: str = Field(min_length=8, max_length=256)


@router.post("/sarvam-key")
def set_sarvam_key(body: SarvamKeyIn, db: Session = Depends(get_db), actor: Actor | None = Depends(_caregiver_if_present)) -> dict[str, Any]:
    """Open on a fresh install (nothing to protect yet); once a key is set, changing it needs a caregiver."""
    if get_settings().env == "production":
        raise Forbidden("Configure the Sarvam key on the server")
    key = body.api_key.strip()
    if not key:
        raise AppError("API key cannot be empty", code="invalid_api_key")
    if service.is_configured() and (actor is None or actor.kind != "caregiver"):
        raise Forbidden("Sign in as a caregiver to change the connected API key")
    service.set_sarvam_key(db, key)
    return {"ai_configured": True}
