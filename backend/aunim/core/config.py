"""Runtime settings. Values come from environment variables or backend/.env (never committed)."""

from __future__ import annotations

import secrets
from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]


def _dev_secret() -> str:
    """Persist a random signing key for local development so tokens survive restarts.

    Production deployments must set AUNIM_SECRET_KEY explicitly.
    """
    path = BACKEND_DIR / ".secret_key"
    if path.exists():
        return path.read_text().strip()
    key = secrets.token_urlsafe(48)
    path.write_text(key)
    path.chmod(0o600)
    return key


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=BACKEND_DIR / ".env", env_prefix="AUNIM_", extra="ignore")

    env: str = "development"
    secret_key: str = ""
    database_url: str = f"sqlite:///{BACKEND_DIR / 'data' / 'aunim.db'}"
    media_dir: Path = BACKEND_DIR / "data" / "media"
    public_base_url: str = "http://localhost:8000"
    cors_origin_regex: str = r"https?://(localhost|127\.0\.0\.1|10\.0\.2\.2|192\.168\.\d+\.\d+)(:\d+)?"
    web_app_dir: Path = BACKEND_DIR / "web"

    access_token_minutes: int = 15
    refresh_token_days: int = 30
    signed_url_seconds: int = 3600
    pairing_code_minutes: int = 10
    invite_days: int = 7

    # Enable only with an SMTP sender and a public HTTPS base URL configured.
    email_verification_required: bool = False
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from: str = ""
    smtp_ssl: bool = False
    email_token_minutes: int = 30

    # Login brute-force limit: N failures per window per (ip, email).
    login_max_failures: int = 5
    login_window_seconds: int = 900

    # Scheduling defaults (ADR-001).
    horizon_days: int = 14
    device_window_hours: int = 72
    worker_poll_seconds: float = 5.0
    run_worker_in_process: bool = True

    # Media limits (bytes).
    max_photo_bytes: int = 15 * 1024 * 1024
    max_audio_bytes: int = 30 * 1024 * 1024
    max_video_bytes: int = 200 * 1024 * 1024

    # AUNiM is API-only: no self-hosted model services. All speech and chat go through Sarvam.
    llm_model_name: str = "sarvam-105b-conversations"  # Sarvam's own chat model, tuned for real-time dialogue
    llm_timeout_seconds: float = 60.0
    llm_rephrase_facts: bool = True
    sarvam_api_key: str = ""
    sarvam_base_url: str = "https://api.sarvam.ai"
    sarvam_timeout_seconds: float = 15.0
    # Tamil replies always wait for the Sarvam voice (Bulbul v4 Flash). The device's own voice is used only if
    # Sarvam is down, fails, or exceeds this safety limit; the audio still finishes in the background and is cached.
    tts_budget_seconds: float = 60.0

    # Non-emergency caregiver requests from the companion (e.g. "wants water").
    request_rate_limit_per_hour: int = 6

    def effective_secret(self) -> str:
        return self.secret_key or _dev_secret()


@lru_cache
def get_settings() -> Settings:
    s = Settings()
    s.media_dir.mkdir(parents=True, exist_ok=True)
    if s.database_url.startswith("sqlite:///"):
        Path(s.database_url.removeprefix("sqlite:///")).parent.mkdir(parents=True, exist_ok=True)
    return s
