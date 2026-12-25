from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy.orm import Session

from aunim.auth import service
from aunim.auth.models import Caregiver, User
from aunim.core.authz import Actor, current_caregiver
from aunim.core.db import get_db

router = APIRouter(prefix="/v1/auth", tags=["auth"])


class RegisterIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    display_name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    locale: str = "en"


class LoginIn(BaseModel):
    email: EmailStr
    password: str


class RefreshIn(BaseModel):
    refresh_token: str


@router.post("/register", status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)) -> dict[str, object]:
    return service.register(db, body.email, body.password, body.display_name, body.phone, body.locale)


@router.post("/login")
def login(body: LoginIn, request: Request, db: Session = Depends(get_db)) -> dict[str, object]:
    ip = request.client.host if request.client else "unknown"
    return service.login(db, body.email, body.password, ip)


@router.post("/refresh")
def refresh(body: RefreshIn, db: Session = Depends(get_db)) -> dict[str, object]:
    return service.refresh(db, body.refresh_token)


@router.post("/logout", status_code=204)
def logout(body: RefreshIn, db: Session = Depends(get_db)) -> None:
    service.logout(db, body.refresh_token)


@router.get("/me")
def me(actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, object]:
    cg = db.get(Caregiver, actor.id)
    user = db.get(User, actor.user_id)
    assert cg and user
    return {"id": cg.id, "display_name": cg.display_name, "email": user.email, "phone": user.phone, "locale": user.locale}


class MeUpdate(BaseModel):
    display_name: str | None = Field(default=None, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    locale: str | None = None


@router.patch("/me")
def update_me(body: MeUpdate, actor: Actor = Depends(current_caregiver), db: Session = Depends(get_db)) -> dict[str, object]:
    cg = db.get(Caregiver, actor.id)
    user = db.get(User, actor.user_id)
    assert cg and user
    if body.display_name:
        cg.display_name = body.display_name.strip()
    if body.phone is not None:
        user.phone = body.phone or None
    if body.locale:
        user.locale = body.locale
    db.commit()
    return me(actor, db)
