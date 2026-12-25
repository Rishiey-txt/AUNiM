from __future__ import annotations

from datetime import datetime
from typing import Any

from sqlalchemy import JSON, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from aunim.core.db import Base, UTCDateTime, created_column, id_column, updated_column


class Medication(Base):
    __tablename__ = "medications"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    name: Mapped[str] = mapped_column(String(200))
    dosage_text: Mapped[str] = mapped_column(String(500))  # caregiver-entered, displayed verbatim (INV-02)
    instructions_text: Mapped[str | None] = mapped_column(Text)  # caregiver-entered, displayed verbatim
    active: Mapped[bool] = mapped_column(default=True)
    start_date: Mapped[str | None] = mapped_column(String(10))
    end_date: Mapped[str | None] = mapped_column(String(10))
    paused_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    discontinued_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()


class Routine(Base):
    __tablename__ = "routines"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    name: Mapped[str] = mapped_column(String(200))
    description: Mapped[str | None] = mapped_column(String(500))
    steps: Mapped[list[Any]] = mapped_column(JSON, default=list)
    icon: Mapped[str] = mapped_column(String(32), default="routine")
    active: Mapped[bool] = mapped_column(default=True)
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()


class CalendarEvent(Base):
    __tablename__ = "calendar_events"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    title: Mapped[str] = mapped_column(String(200))
    kind: Mapped[str] = mapped_column(String(16), default="general")  # general|birthday|anniversary|visit|appointment
    starts_at_local: Mapped[str] = mapped_column(String(16))  # YYYY-MM-DDTHH:MM in patient timezone
    ends_at_local: Mapped[str | None] = mapped_column(String(16))
    all_day: Mapped[bool] = mapped_column(default=False)
    rrule: Mapped[str | None] = mapped_column(String(255))
    location: Mapped[str | None] = mapped_column(String(200))
    notes: Mapped[str | None] = mapped_column(Text)
    family_member_id: Mapped[str | None] = mapped_column(String(36))
    cancelled_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    created_by: Mapped[str] = mapped_column(String(36))
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()


class Schedule(Base):
    __tablename__ = "schedules"
    id: Mapped[str] = id_column()
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    kind: Mapped[str] = mapped_column(String(12))  # medication | routine | event
    medication_id: Mapped[str | None] = mapped_column(ForeignKey("medications.id"), index=True)
    routine_id: Mapped[str | None] = mapped_column(ForeignKey("routines.id"), index=True)
    calendar_event_id: Mapped[str | None] = mapped_column(ForeignKey("calendar_events.id"), index=True)
    rrule: Mapped[str | None] = mapped_column(String(255))  # RFC 5545 RRULE body, e.g. FREQ=DAILY
    dtstart_local: Mapped[str] = mapped_column(String(16))  # YYYY-MM-DDTHH:MM
    timezone: Mapped[str] = mapped_column(String(64))
    until_local: Mapped[str | None] = mapped_column(String(16))
    version: Mapped[int] = mapped_column(Integer, default=1)
    lead_times_min: Mapped[list[Any]] = mapped_column(JSON, default=lambda: [0])
    followup_window_min: Mapped[int] = mapped_column(Integer, default=30)
    grace_window_min: Mapped[int] = mapped_column(Integer, default=60)
    max_snoozes: Mapped[int] = mapped_column(Integer, default=2)
    snooze_min: Mapped[int] = mapped_column(Integer, default=10)
    escalate_on_unconfirmed: Mapped[bool] = mapped_column(default=False)
    paused_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    ended_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    created_at: Mapped[datetime] = created_column()
    updated_at: Mapped[datetime] = updated_column()


class Occurrence(Base):
    __tablename__ = "occurrences"
    __table_args__ = (UniqueConstraint("schedule_id", "scheduled_for_utc"),)
    id: Mapped[str] = id_column()
    schedule_id: Mapped[str] = mapped_column(ForeignKey("schedules.id"), index=True)
    schedule_version: Mapped[int] = mapped_column(Integer)
    patient_id: Mapped[str] = mapped_column(ForeignKey("patients.id"), index=True)
    kind: Mapped[str] = mapped_column(String(12))
    scheduled_for_utc: Mapped[datetime] = mapped_column(UTCDateTime, index=True)
    status: Mapped[str] = mapped_column(String(20), default="scheduled", index=True)
    status_reason: Mapped[str | None] = mapped_column(String(64))
    late: Mapped[bool] = mapped_column(default=False)
    fired_late: Mapped[bool] = mapped_column(default=False)
    snooze_count: Mapped[int] = mapped_column(Integer, default=0)
    escalated_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    last_event_at: Mapped[datetime | None] = mapped_column(UTCDateTime)


class ReminderEvent(Base):
    __tablename__ = "reminder_events"
    id: Mapped[str] = id_column()
    occurrence_id: Mapped[str] = mapped_column(ForeignKey("occurrences.id"), index=True)
    device_id: Mapped[str | None] = mapped_column(String(36))  # null for server-generated events
    event_id: Mapped[str] = mapped_column(String(36), unique=True)
    type: Mapped[str] = mapped_column(String(24))
    occurred_at_utc: Mapped[datetime] = mapped_column(UTCDateTime)
    received_at: Mapped[datetime] = created_column()
    clock_confidence: Mapped[str] = mapped_column(String(8), default="high")
    payload: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)


class Job(Base):
    __tablename__ = "jobs"
    id: Mapped[str] = id_column()
    kind: Mapped[str] = mapped_column(String(48), index=True)
    dedupe_key: Mapped[str | None] = mapped_column(String(128), unique=True)
    run_at: Mapped[datetime] = mapped_column(UTCDateTime, index=True)
    payload: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    locked_by: Mapped[str | None] = mapped_column(String(64))
    locked_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    last_error: Mapped[str | None] = mapped_column(String(500))
    done_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
