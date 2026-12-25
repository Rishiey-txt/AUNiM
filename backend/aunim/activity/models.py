from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column


class ActivityEvent(Base):
    __tablename__ = "activity_events"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(36))
    event_id: Mapped[str] = mapped_column(String(36), unique=True)
    type: Mapped[str] = mapped_column(String(32))  # memory_viewed | memory_played | conversation | device_online ...
    occurred_at_utc: Mapped[datetime] = mapped_column(UTCDateTime, index=True)
    clock_confidence: Mapped[str] = mapped_column(String(8), default="high")
    received_at: Mapped[datetime] = created_column()
    payload: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)


class MealEntry(Base):
    __tablename__ = "meal_entries"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    meal: Mapped[str] = mapped_column(String(12))  # breakfast | lunch | dinner | snack | drink
    description: Mapped[str | None] = mapped_column(String(500))
    entered_by: Mapped[str] = mapped_column(String(36))
    occurred_at_utc: Mapped[datetime] = mapped_column(UTCDateTime, index=True)
    created_at: Mapped[datetime] = created_column()


class Observation(Base):
    """Caregiver-entered (or, later, rule-generated) observation. Never a clinical conclusion (INV-05)."""

    __tablename__ = "observations"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    rule_id: Mapped[str | None] = mapped_column(String(64))
    period: Mapped[str | None] = mapped_column(String(32))
    summary_text: Mapped[str] = mapped_column(Text)
    label: Mapped[str] = mapped_column(String(16), default="note")  # positive | note | concern
    evidence: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    source: Mapped[str] = mapped_column(String(12), default="caregiver")
    limitations_text: Mapped[str | None] = mapped_column(String(500))
    observed_at: Mapped[datetime] = mapped_column(UTCDateTime, index=True)
    created_by: Mapped[str | None] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    reviewed_by: Mapped[str | None] = mapped_column(String(36))


class WeeklyReport(Base):
    __tablename__ = "weekly_reports"
    __table_args__ = (UniqueConstraint("patient_id", "week"),)
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    week: Mapped[str] = mapped_column(String(10))  # ISO week, e.g. 2026-W44
    content: Mapped[dict[str, Any]] = mapped_column(JSON)
    generated_at: Mapped[datetime] = created_column()


class ConversationSession(Base):
    __tablename__ = "conversation_sessions"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(36))
    mode: Mapped[str] = mapped_column(String(12), default="free")  # free | reminiscence | limited
    memory_id: Mapped[str | None] = mapped_column(String(36))
    started_at: Mapped[datetime] = created_column()
    ended_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    last_turn_at: Mapped[datetime | None] = mapped_column(UTCDateTime)


class ConversationTurn(Base):
    """Turn metadata only; transcripts are not stored by default (OD-12)."""

    __tablename__ = "conversation_turns"
    id: Mapped[str] = id_column()
    session_id: Mapped[str] = mapped_column(ForeignKey("conversation_sessions.id"), index=True)
    patient_id: Mapped[str] = mapped_column(String(36), index=True)
    turn_index: Mapped[int] = mapped_column()
    input_language: Mapped[str | None] = mapped_column(String(8))
    intent: Mapped[str] = mapped_column(String(32))
    reply_language: Mapped[str] = mapped_column(String(8))
    reply_source: Mapped[str] = mapped_column(String(16))  # llm | composer | fallback | deterministic
    cited_record_ids: Mapped[list[Any]] = mapped_column(JSON, default=list)
    validator_results: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    latency_ms: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    action: Mapped[dict[str, Any] | None] = mapped_column(JSON)
    transcript_ref: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = created_column()
