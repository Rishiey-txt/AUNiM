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
    web_app_dir: Path = BACKEND_DIR.parent / "apps" / "aunim_app" / "build" / "web"

    access_token_minutes: int = 15
    refresh_token_days: int = 30
    signed_url_seconds: int = 3600
    pairing_code_minutes: int = 10
    invite_days: int = 7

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

    # Self-hosted open-source model services (D1 profile P1).
    llm_base_url: str = "http://127.0.0.1:8081"  # llama.cpp llama-server running Tamil-LM-2B (GGUF)
    llm_model_name: str = "tamil-lm-2b-instruct"
    llm_timeout_seconds: float = 60.0
    llm_rephrase_facts: bool = True
    stt_base_url: str = "http://127.0.0.1:8082"  # IndicConformer service (models/stt_service)
    tts_base_url: str = "http://127.0.0.1:8083"  # IndicF5 service (models/tts_service)
    model_timeout_seconds: float = 120.0
    # Tamil replies always wait for the IndicF5 voice (~6 s per Tamil part on an M4). The device's own voice is used only
    # if IndicF5 is down, fails, or exceeds this safety limit; the audio still finishes in the background and is cached.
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
