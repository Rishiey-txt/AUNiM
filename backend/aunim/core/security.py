"""Password hashing (argon2id), JWT access tokens, opaque token hashing and signed media URLs."""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
from datetime import datetime, timedelta
from typing import Any

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError, VerifyMismatchError

from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.errors import Unauthorized

_hasher = PasswordHasher()  # argon2id by default


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password_hash: str, password: str) -> bool:
    try:
        return _hasher.verify(password_hash, password)
    except (VerifyMismatchError, VerificationError, InvalidHashError):
        return False


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def new_opaque_token(prefix: str) -> str:
    return f"{prefix}_{secrets.token_urlsafe(32)}"


def numeric_code(digits: int = 8) -> str:
    return "".join(str(secrets.randbelow(10)) for _ in range(digits))


def create_access_token(user_id: str, caregiver_id: str, email_verified: bool = False) -> tuple[str, datetime]:
    s = get_settings()
    exp = utcnow() + timedelta(minutes=s.access_token_minutes)
    token = jwt.encode(
        {"sub": user_id, "cg": caregiver_id, "typ": "access", "ev": email_verified, "exp": exp, "iat": utcnow()},
        s.effective_secret(),
        algorithm="HS256",
    )
    return token, exp


def decode_access_token(token: str) -> dict[str, Any]:
    try:
        data = jwt.decode(
            token,
            get_settings().effective_secret(),
            algorithms=["HS256"],
            options={"verify_exp": False, "verify_iat": False, "verify_nbf": False},
        )
    except jwt.PyJWTError as exc:
        raise Unauthorized("Invalid token", code="invalid_token") from exc
    # Expiry is checked against the injectable clock, not the wall clock.
    if data.get("typ") != "access" or int(data.get("exp", 0)) < int(utcnow().timestamp()):
        raise Unauthorized("Token expired", code="token_expired")
    return data


def _sig(message: str) -> str:
    mac = hmac.new(get_settings().effective_secret().encode(), message.encode(), hashlib.sha256).digest()
    return base64.urlsafe_b64encode(mac).decode().rstrip("=")


def sign_path(path: str, ttl_seconds: int | None = None) -> str:
    """Return `path?exp=..&sig=..` valid for ttl seconds."""
    ttl = ttl_seconds or get_settings().signed_url_seconds
    exp = int((utcnow() + timedelta(seconds=ttl)).timestamp())
    return f"{path}?exp={exp}&sig={_sig(f'{path}|{exp}')}"


def verify_signed_path(path: str, exp: int, sig: str) -> bool:
    if exp < int(utcnow().timestamp()):
        return False
    return hmac.compare_digest(_sig(f"{path}|{exp}"), sig)
