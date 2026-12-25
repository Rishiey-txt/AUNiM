from __future__ import annotations

from datetime import datetime

from sqlalchemy import JSON, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column, updated_column


class FamilyMember(Base):
    __tablename__ = "family_members"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    name: Mapped[str] = mapped_column(String(120))
    aliases: Mapped[list[str]] = mapped_column(JSON, default=list)  # incl. Tamil-script and nickname forms
    relationship: Mapped[str] = mapped_column(String(64))
    pronunciation_hint: Mapped[str | None] = mapped_column(String(120))
    phone: Mapped[str | None] = mapped_column(String(32))
    photo_media_id: Mapped[str | None] = mapped_column(String(36))
    notes: Mapped[str | None] = mapped_column(Text)
    is_quick_call: Mapped[bool] = mapped_column(default=False)
    source: Mapped[str] = mapped_column(String(12), default="caregiver")
    verification: Mapped[str] = mapped_column(String(12), default="verified")
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()
    archived_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
