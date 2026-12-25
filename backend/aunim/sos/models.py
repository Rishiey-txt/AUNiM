from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column


class SOSEvent(Base):
    __tablename__ = "sos_events"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(36))
    event_id: Mapped[str] = mapped_column(String(36), unique=True)
    trigger: Mapped[str] = mapped_column(String(16), default="button")  # button | voice_confirmed | hardware
    created_at_utc: Mapped[datetime] = mapped_column(UTCDateTime)
    clock_confidence: Mapped[str] = mapped_column(String(8), default="high")
    received_at: Mapped[datetime] = created_column()
    location: Mapped[dict[str, Any] | None] = mapped_column(JSON)
    # queued | sent | delivered | failed | acknowledged | resolved  (local_only exists only on the device)
    status: Mapped[str] = mapped_column(String(16), default="queued")
    escalation_count: Mapped[int] = mapped_column(Integer, default=0)
    last_dispatch_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    acknowledged_by: Mapped[str | None] = mapped_column(String(36))
    acknowledged_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    resolved_by: Mapped[str | None] = mapped_column(String(36))
    resolved_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    resolution_note: Mapped[str | None] = mapped_column(String(500))
