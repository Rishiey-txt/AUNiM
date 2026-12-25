"""Single-row table for settings configured at runtime from the app, instead of backend/.env."""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import String
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, updated_column

SINGLETON_ID = "singleton"


class SystemConfig(Base):
    __tablename__ = "system_config"
    id: Mapped[str] = mapped_column(String(16), primary_key=True, default=lambda: SINGLETON_ID)
    sarvam_api_key: Mapped[str | None] = mapped_column(String(256))
    updated_at: Mapped[datetime] = updated_column()
