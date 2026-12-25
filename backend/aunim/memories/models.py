from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column, updated_column

CATEGORIES = ("childhood", "school", "marriage", "family", "travel", "festivals", "work", "friends", "home", "other")


class Memory(Base):
    __tablename__ = "memories"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    title: Mapped[str] = mapped_column(String(200))
    story: Mapped[str | None] = mapped_column(Text)
    category: Mapped[str] = mapped_column(String(32), default="other")
    year_approx: Mapped[int | None] = mapped_column(Integer)
    year_from: Mapped[int | None] = mapped_column(Integer)
    year_to: Mapped[int | None] = mapped_column(Integer)
    place: Mapped[str | None] = mapped_column(String(200))
    # Caregiver-approved description of the primary photo (from an approved AI draft or typed by a caregiver).
    photo_description: Mapped[str | None] = mapped_column(Text)
    photo_description_source: Mapped[str | None] = mapped_column(String(12))
    pinned: Mapped[bool] = mapped_column(default=False)
    safe_topic: Mapped[bool] = mapped_column(default=True)
    nfc_tag_id: Mapped[str | None] = mapped_column(String(64))
    source: Mapped[str] = mapped_column(String(12), default="caregiver")
    verification: Mapped[str] = mapped_column(String(12), default="verified")
    approved_by: Mapped[str | None] = mapped_column(String(36))
    approved_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()
    archived_at: Mapped[datetime | None] = mapped_column(UTCDateTime)


class MemoryPerson(Base):
    __tablename__ = "memory_people"
    memory_id: Mapped[str] = mapped_column(ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True)
    family_member_id: Mapped[str] = mapped_column(ForeignKey("family_members.id", ondelete="CASCADE"), primary_key=True)


class MemoryTag(Base):
    __tablename__ = "memory_tags"
    memory_id: Mapped[str] = mapped_column(ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True)
    tag: Mapped[str] = mapped_column(String(64), primary_key=True)
    tag_norm: Mapped[str] = mapped_column(String(64), index=True)


class MemoryMedia(Base):
    __tablename__ = "memory_media"
    memory_id: Mapped[str] = mapped_column(ForeignKey("memories.id", ondelete="CASCADE"), primary_key=True)
    media_id: Mapped[str] = mapped_column(ForeignKey("media.id", ondelete="CASCADE"), primary_key=True)
    role: Mapped[str] = mapped_column(String(12))  # primary | supporting | narration


class AIDraft(Base):
    __tablename__ = "ai_drafts"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    target_type: Mapped[str] = mapped_column(String(32))
    target_id: Mapped[str] = mapped_column(String(36))
    kind: Mapped[str] = mapped_column(String(24))  # photo_description | summary | tags
    content: Mapped[dict[str, Any]] = mapped_column(JSON)
    model_info: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    status: Mapped[str] = mapped_column(String(12), default="pending")  # pending | approved | rejected
    reviewed_by: Mapped[str | None] = mapped_column(String(36))
    reviewed_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    created_at: Mapped[datetime] = created_column()
