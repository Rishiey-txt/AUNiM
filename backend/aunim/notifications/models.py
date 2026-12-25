from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column


class Notification(Base):
    """One caregiver-facing alert. The in-app channel delivers it when the caregiver's app fetches and acknowledges
    receipt; until then it is only `sent` (handed to the channel), never `delivered`."""

    __tablename__ = "notifications"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    caregiver_id: Mapped[str] = mapped_column(ForeignKey("caregivers.id"), index=True)
    kind: Mapped[str] = mapped_column(String(32))  # sos | reminder_unconfirmed | reminder_missed | request | device
    priority: Mapped[str] = mapped_column(String(8), default="normal")  # normal | high | critical
    title: Mapped[str] = mapped_column(String(200))
    body: Mapped[str] = mapped_column(Text)
    ref_type: Mapped[str | None] = mapped_column(String(32))
    ref_id: Mapped[str | None] = mapped_column(String(36))
    dedupe_key: Mapped[str | None] = mapped_column(String(160), unique=True)
    data: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    created_at: Mapped[datetime] = created_column()
    delivered_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    read_at: Mapped[datetime | None] = mapped_column(UTCDateTime)


class NotificationAttempt(Base):
    __tablename__ = "notification_attempts"
    id: Mapped[str] = id_column()
    notification_id: Mapped[str | None] = mapped_column(String(36), index=True)
    sos_event_id: Mapped[str | None] = mapped_column(String(36), index=True)
    occurrence_id: Mapped[str | None] = mapped_column(String(36))
    channel: Mapped[str] = mapped_column(String(8))  # in_app | push | sms | call
    recipient_caregiver_id: Mapped[str] = mapped_column(String(36))
    provider_message_id: Mapped[str | None] = mapped_column(String(128))
    status: Mapped[str] = mapped_column(String(12))  # sent | delivered | failed
    error: Mapped[str | None] = mapped_column(String(255))
    attempted_at: Mapped[datetime] = created_column()
    delivered_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
