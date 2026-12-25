"""Process-wide cache of the Sarvam API key configured from the app's first-run setup screen.

Loaded from the database once at startup (`service.load_into_runtime`) and updated whenever
`POST /v1/system/sarvam-key` succeeds. Takes priority over `AUNIM_SARVAM_API_KEY` in backend/.env,
which still works unchanged for local development.
"""

from __future__ import annotations

_key: str | None = None


def get() -> str | None:
    return _key


def set(key: str | None) -> None:
    global _key
    _key = key


def effective(env_key: str) -> str:
    return _key or env_key
