from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column, updated_column


class Patient(Base):
    __tablename__ = "patients"
    id: Mapped[str] = id_column()
    display_name: Mapped[str] = mapped_column(String(120))
    preferred_name: Mapped[str | None] = mapped_column(String(120))
    birth_year: Mapped[int | None] = mapped_column(Integer)
    date_of_birth: Mapped[str | None] = mapped_column(String(10))  # YYYY-MM-DD, caregiver-entered
    timezone: Mapped[str] = mapped_column(String(64), default="Asia/Kolkata")
    reply_language: Mapped[str] = mapped_column(String(8), default="mirror")  # ta | en | ta-Latn | mirror
    speech_rate: Mapped[str] = mapped_column(String(8), default="slow")  # slow | normal
    voice: Mapped[str] = mapped_column(String(32), default="female_ta")
    accessibility: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    about: Mapped[str | None] = mapped_column(Text)
    health_notes: Mapped[str | None] = mapped_column(Text)  # caregiver-entered, displayed verbatim
    photo_media_id: Mapped[str | None] = mapped_column(String(36))
    settings_pin_hash: Mapped[str | None] = mapped_column(String(255))
    sos_policy: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    orientation_times: Mapped[list[str]] = mapped_column(JSON, default=list)  # local HH:MM
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()


class CaregiverPatientLink(Base):
    __tablename__ = "caregiver_patient_links"
    __table_args__ = (UniqueConstraint("caregiver_id", "patient_id"),)
    id: Mapped[str] = id_column()
    caregiver_id: Mapped[str] = mapped_column(ForeignKey("caregivers.id"), index=True)
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    role: Mapped[str] = mapped_column(String(16))  # admin | editor | viewer
    relationship: Mapped[str | None] = mapped_column(String(64))
    permissions: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    invited_by: Mapped[str | None] = mapped_column(String(36))
    accepted_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    revoked_at: Mapped[datetime | None] = mapped_column(UTCDateTime)


class CaregiverInvite(Base):
    __tablename__ = "caregiver_invites"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    code_hash: Mapped[str] = mapped_column(String(64), unique=True)
    role: Mapped[str] = mapped_column(String(16))
    email: Mapped[str | None] = mapped_column(String(320))
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    expires_at: Mapped[datetime] = mapped_column(UTCDateTime)
    accepted_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    accepted_by: Mapped[str | None] = mapped_column(String(36))
