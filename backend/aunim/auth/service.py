from __future__ import annotations

import threading
import time
from collections import defaultdict, deque
from datetime import timedelta

from sqlalchemy import select, update
from sqlalchemy.orm import Session

from aunim.auth.models import Caregiver, RefreshToken, User
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.errors import Forbidden, Conflict, TooManyRequests, Unauthorized
from aunim.core.ids import uuid7
from aunim.core.logging import log
from aunim.core.security import (
    create_access_token,
    hash_password,
    hash_token,
    new_opaque_token,
    verify_password,
)


class LoginRateLimiter:
    """Sliding-window limiter on failed logins keyed by (ip, email)."""

    def __init__(self) -> None:
        self._fails: dict[tuple[str, str], deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def _prune(self, key: tuple[str, str]) -> deque[float]:
        window = get_settings().login_window_seconds
        q = self._fails[key]
        now = time.monotonic()
        while q and now - q[0] > window:
            q.popleft()
        return q

    def check(self, ip: str, email: str) -> None:
        with self._lock:
            if len(self._prune((ip, email))) >= get_settings().login_max_failures:
                raise TooManyRequests("Too many failed sign-in attempts. Try again later.")

    def fail(self, ip: str, email: str) -> None:
        with self._lock:
            self._prune((ip, email)).append(time.monotonic())

    def reset(self, ip: str, email: str) -> None:
        with self._lock:
            self._fails.pop((ip, email), None)


limiter = LoginRateLimiter()


def _issue_tokens(db: Session, user: User, caregiver: Caregiver, family_id: str | None = None) -> dict[str, object]:
    access, exp = create_access_token(user.id, caregiver.id, user.email_verified_at is not None)
    refresh = new_opaque_token("rt")
    db.add(
        RefreshToken(
            user_id=user.id,
            family_id=family_id or uuid7(),
            token_hash=hash_token(refresh),
            expires_at=utcnow() + timedelta(days=get_settings().refresh_token_days),
        )
    )
    db.commit()
    return {
        "access_token": access,
        "access_expires_at": exp.isoformat(),
        "refresh_token": refresh,
        "caregiver": {"id": caregiver.id, "display_name": caregiver.display_name, "email": user.email},
    }


def register(db: Session, email: str, password: str, display_name: str, phone: str | None, locale: str) -> dict[str, object]:
    email = email.strip().lower()
    if db.scalar(select(User).where(User.email == email)):
        raise Conflict("An account with this email already exists", code="email_taken")
    user = User(email=email, password_hash=hash_password(password), phone=phone, locale=locale)
    db.add(user)
    db.flush()
    caregiver = Caregiver(user_id=user.id, display_name=display_name.strip())
    db.add(caregiver)
    db.flush()
    log("auth.registered", caregiver_id=caregiver.id)
    if get_settings().email_verification_required:
        from aunim.auth.email_verification import issue
        issue(db, user)
        return {"verification_required": True}
    return _issue_tokens(db, user, caregiver)


def login(db: Session, email: str, password: str, ip: str) -> dict[str, object]:
    email = email.strip().lower()
    limiter.check(ip, email)
    user = db.scalar(select(User).where(User.email == email))
    if user is None or user.disabled_at is not None or not verify_password(user.password_hash, password):
        limiter.fail(ip, email)
        raise Unauthorized("Email or password is incorrect", code="invalid_credentials")
    limiter.reset(ip, email)
    if get_settings().email_verification_required and user.email_verified_at is None:
        raise Forbidden("Verify your email before signing in.", code="email_unverified")
    caregiver = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
    assert caregiver is not None
    return _issue_tokens(db, user, caregiver)


def refresh(db: Session, token: str) -> dict[str, object]:
    row = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)))
    if row is None:
        raise Unauthorized("Invalid refresh token", code="invalid_refresh")
    now = utcnow()
    if row.used_at is not None or row.revoked_at is not None:
        # Reuse of a rotated token: assume theft and revoke the whole family.
        db.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == row.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=now)
        )
        db.commit()
        log("auth.refresh_reuse_detected", level=30)
        raise Unauthorized("Session revoked. Please sign in again.", code="refresh_reused")
    if row.expires_at < now:
        raise Unauthorized("Session expired", code="refresh_expired")
    row.used_at = now
    user = db.get(User, row.user_id)
    caregiver = db.scalar(select(Caregiver).where(Caregiver.user_id == row.user_id))
    if user is None or caregiver is None or user.disabled_at is not None or (
        get_settings().email_verification_required and user.email_verified_at is None
    ):
        raise Unauthorized("Account disabled", code="account_disabled")
    return _issue_tokens(db, user, caregiver, family_id=row.family_id)


def logout(db: Session, token: str) -> None:
    row = db.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)))
    if row is not None:
        db.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == row.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=utcnow())
        )
        db.commit()
