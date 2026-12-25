from __future__ import annotations

from sqlalchemy.orm import Session

from aunim.core.config import get_settings
from aunim.system import runtime
from aunim.system.models import SINGLETON_ID, SystemConfig


def is_configured() -> bool:
    """Whether a usable Sarvam key exists, from either the setup screen or backend/.env."""
    return bool(runtime.effective(get_settings().sarvam_api_key))


def load_into_runtime(db: Session) -> None:
    """Called once at startup: primes the process cache from whatever was saved last time."""
    row = db.get(SystemConfig, SINGLETON_ID)
    runtime.set(row.sarvam_api_key if row and row.sarvam_api_key else None)


def set_sarvam_key(db: Session, key: str) -> None:
    row = db.get(SystemConfig, SINGLETON_ID)
    if row is None:
        db.add(SystemConfig(id=SINGLETON_ID, sarvam_api_key=key))
    else:
        row.sarvam_api_key = key
    db.commit()
    runtime.set(key)
