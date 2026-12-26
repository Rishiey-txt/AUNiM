from __future__ import annotations

from fastapi import APIRouter, Depends, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy.orm import Session

from aunim.auth import service
from aunim.auth.models import Caregiver, User
from aunim.core.profile_validation import PhoneNumber
from aunim.core.authz import Actor, current_caregiver
from aunim.core.db import get_db
from aunim.core.config import get_settings

router = APIRouter(prefix="/v1/auth", tags=["auth"])


class RegisterIn(BaseModel):
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    display_name: str = Field(min_length=1, max_length=120)
    phone: PhoneNumber | None = None
    locale: str = "en"


class LoginIn(BaseModel):
    email: EmailStr
    password: str


class RefreshIn(BaseModel):
    refresh_token: str


@router.post("/register", status_code=201)
def register(body: RegisterIn, request: Request, db: Session = Depends(get_db)) -> dict[str, object]:
    if get_settings().email_verification_required:
        ip = request.client.host if request.client else "unknown"
        resend_limiter.check(ip, "registration")
        resend_limiter.fail(ip, "registration")
    return service.register(db, body.email, body.password, body.display_name, body.phone or None, body.locale)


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
    phone: PhoneNumber | None = None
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


resend_limiter = service.LoginRateLimiter()


class EmailIn(BaseModel):
    email: EmailStr


class VerifyEmailIn(BaseModel):
    token: str = Field(min_length=20, max_length=200)
    password: str = Field(min_length=8, max_length=128)


@router.post("/resend-verification")
def resend_verification(body: EmailIn, request: Request, db: Session = Depends(get_db)) -> dict[str, str]:
    from aunim.auth import email_verification
    from sqlalchemy import select

    # A uniform response avoids disclosing whether an address is registered.
    ip = request.client.host if request.client else "unknown"
    resend_limiter.check(ip, "verification")
    resend_limiter.fail(ip, "verification")
    if get_settings().email_verification_required:
        user = db.scalar(select(User).where(User.email == body.email.strip().lower()))
        if user and user.email_verified_at is None and user.disabled_at is None:
            email_verification.issue(db, user)
    return {"status": "accepted"}


@router.post("/verify-email")
def verify_email(body: VerifyEmailIn, db: Session = Depends(get_db)) -> dict[str, str]:
    from aunim.auth.email_verification import verify
    verify(db, body.token, body.password)
    return {"status": "verified"}


@router.get("/verify-email", response_class=HTMLResponse, include_in_schema=False)
def verification_page() -> HTMLResponse:
    return HTMLResponse(_VERIFY_PAGE, headers={
        "Cache-Control": "no-store", "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; form-action 'none'; base-uri 'none'",
    })


_VERIFY_PAGE = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Verify AUNiM email</title>
<style>body{font:18px system-ui;background:#151515;color:white;margin:0;padding:32px}
main{max-width:420px;margin:12vh auto}input,button{box-sizing:border-box;width:100%;padding:14px;margin:10px 0;font:inherit;border-radius:10px}
button{background:#ff6a1a;border:0;color:#111;cursor:pointer}</style>
<main><h1>Verify your email</h1><p>Set your password to finish verifying your AUNiM account.</p>
<form id="form"><label for="password">Password (at least 8 characters)</label>
<input id="password" type="password" minlength="8" maxlength="128" autocomplete="new-password" required>
<button>Verify email</button></form><p id="status" role="status"></p></main>
<script>
const token = new URLSearchParams(location.hash.slice(1)).get('token');
history.replaceState(null, '', location.pathname);
const form = document.getElementById('form'), status = document.getElementById('status');
if (!token) { form.hidden = true; status.textContent = 'Missing verification link.'; }
form.addEventListener('submit', async e => {
 e.preventDefault(); const button = form.querySelector('button'); button.disabled = true;
 try {
  const res = await fetch(location.pathname, {method:'POST',headers:{'Content-Type':'application/json'},
   body:JSON.stringify({token, password:document.getElementById('password').value})});
  if (!res.ok) throw Error();
  form.hidden = true; status.textContent = 'Email verified. Return to AUNiM and sign in.';
 } catch (_) { status.textContent = 'Link invalid or expired. Request a new link in AUNiM.'; button.disabled = false; }
});
</script></html>"""
