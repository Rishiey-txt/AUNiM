"""Timeline, dashboard summary and weekly report (T5.1, T5.2).

Wording rules: describe what was recorded, with its source. Never infer meals, sleep, mood, cognition or ingestion
from missing data — gaps are reported as "not recorded"."""

from __future__ import annotations

from collections import Counter
from datetime import date, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.activity.models import (
    ActivityEvent,
    ConversationSession,
    ConversationTurn,
    MealEntry,
    Observation,
    WeeklyReport,
)
from aunim.core.clock import utcnow
from aunim.devices.models import Device
from aunim.memories.models import Memory
from aunim.patients.models import Patient
from aunim.scheduling.models import Occurrence, ReminderEvent
from aunim.scheduling.service import describe_occurrences, local_day_bounds
from aunim.sos.models import SOSEvent

STATUS_LABEL = {
    "scheduled": "Scheduled", "triggered": "Reminder playing", "acknowledged": "Acknowledged (not a report of taking)",
    "snoozed": "Snoozed", "reported_taken": "Patient reported taken", "reported_not_taken": "Patient reported not taken",
    "completed": "Marked done", "missed": "Reminder played, no response", "unknown": "No information from device",
    "cancelled": "Cancelled",
}
EVENT_LABEL = {
    "fired": "Reminder played", "fired_late": "Reminder played late (after restart)", "acknowledged": "Acknowledged",
    "snoozed": "Snoozed", "report_taken": "Reported taken", "report_not_taken": "Reported not taken",
    "completed": "Marked done", "missed": "No response", "server_unknown": "No device evidence",
}
ACTIVITY_LABEL = {"memory_viewed": "Viewed a memory", "memory_played": "Played a voice memory",
                  "orientation_played": "Heard orientation announcement", "limited_mode": "Used offline mode",
                  "caregiver_request": "Asked for help"}


def timeline(db: Session, patient: Patient, day: str | None = None) -> dict[str, Any]:
    start, end = local_day_bounds(patient.timezone, day)
    tz = ZoneInfo(patient.timezone)
    items: list[dict[str, Any]] = []

    occs = list(db.scalars(select(Occurrence).where(Occurrence.patient_id == patient.id,
                                                    Occurrence.scheduled_for_utc >= start, Occurrence.scheduled_for_utc < end,
                                                    Occurrence.status != "cancelled")))
    described = {o["id"]: o for o in describe_occurrences(db, occs)}
    for o in occs:
        d = described[o.id]
        events = db.scalars(select(ReminderEvent).where(ReminderEvent.occurrence_id == o.id)
                            .order_by(ReminderEvent.occurred_at_utc)).all()
        items.append({
            "at": o.scheduled_for_utc.isoformat(), "type": f"{o.kind}_reminder", "title": d.get("title", o.kind),
            "detail": d.get("dosage_text") or d.get("detail"), "status": o.status,
            "status_label": STATUS_LABEL.get(o.status, o.status), "late": o.late,
            "source": "device" if any(e.device_id for e in events) else ("server" if events else "schedule"),
            "events": [{"type": e.type, "label": EVENT_LABEL.get(e.type, e.type), "at": e.occurred_at_utc.isoformat(),
                        "source": "device" if e.device_id else "server", "clock_confidence": e.clock_confidence}
                       for e in events if e.type in EVENT_LABEL],
            "ref_id": o.id,
        })

    for a in db.scalars(select(ActivityEvent).where(ActivityEvent.patient_id == patient.id,
                                                    ActivityEvent.occurred_at_utc >= start, ActivityEvent.occurred_at_utc < end)):
        title = ACTIVITY_LABEL.get(a.type, a.type.replace("_", " ").capitalize())
        if a.type in ("memory_viewed", "memory_played") and a.payload.get("memory_id"):
            m = db.get(Memory, a.payload["memory_id"])
            title = f"{title}: {m.title}" if m else title
        items.append({"at": a.occurred_at_utc.isoformat(), "type": a.type, "title": title, "source": "device",
                      "clock_confidence": a.clock_confidence})

    for s in db.scalars(select(ConversationSession).where(ConversationSession.patient_id == patient.id,
                                                          ConversationSession.started_at >= start,
                                                          ConversationSession.started_at < end)):
        turns = db.scalars(select(ConversationTurn).where(ConversationTurn.session_id == s.id)).all()
        if not turns:
            continue
        last = s.last_turn_at or s.started_at
        mins = max(1, round((last - s.started_at).total_seconds() / 60))
        items.append({"at": s.started_at.isoformat(), "type": "conversation",
                      "title": f"Voice conversation ({len(turns)} turns, ~{mins} min)",
                      "detail": "Reminiscence" if s.mode == "reminiscence" else None, "source": "device"})

    meals = list(db.scalars(select(MealEntry).where(MealEntry.patient_id == patient.id,
                                                    MealEntry.occurred_at_utc >= start, MealEntry.occurred_at_utc < end)))
    for m in meals:
        items.append({"at": m.occurred_at_utc.isoformat(), "type": "meal", "title": m.meal.capitalize(),
                      "detail": m.description, "source": "caregiver", "ref_id": m.id})

    for e in db.scalars(select(SOSEvent).where(SOSEvent.patient_id == patient.id, SOSEvent.received_at >= start,
                                               SOSEvent.received_at < end)):
        items.append({"at": e.created_at_utc.isoformat(), "type": "sos", "title": "SOS requested", "status": e.status,
                      "source": "device", "clock_confidence": e.clock_confidence, "ref_id": e.id})

    for ob in db.scalars(select(Observation).where(Observation.patient_id == patient.id, Observation.observed_at >= start,
                                                   Observation.observed_at < end)):
        items.append({"at": ob.observed_at.isoformat(), "type": "observation", "title": ob.summary_text,
                      "status": ob.label, "source": ob.source, "ref_id": ob.id})

    items.sort(key=lambda i: i["at"])
    recorded_meals = {m.meal for m in meals}
    gaps = [{"type": "meal", "meal": meal, "label": f"{meal.capitalize()}: not recorded"}
            for meal in ("breakfast", "lunch", "dinner") if meal not in recorded_meals]
    local_day = start.astimezone(tz).date().isoformat()
    return {"date": local_day, "timezone": patient.timezone, "items": items, "not_recorded": gaps}


def dashboard(db: Session, patient: Patient) -> dict[str, Any]:
    now = utcnow()
    start, end = local_day_bounds(patient.timezone)
    today = list(db.scalars(select(Occurrence).where(Occurrence.patient_id == patient.id, Occurrence.scheduled_for_utc >= start,
                                                     Occurrence.scheduled_for_utc < end, Occurrence.status != "cancelled")
                            .order_by(Occurrence.scheduled_for_utc)))
    pending = [o for o in today if o.status in ("scheduled", "triggered", "snoozed")]
    unusual = [o for o in today if o.status in ("missed", "unknown", "reported_not_taken")]
    sos_today = db.scalars(select(SOSEvent).where(SOSEvent.patient_id == patient.id, SOSEvent.received_at >= start)).all()
    week_ago = now - timedelta(days=7)
    meds = list(db.scalars(select(Occurrence).where(Occurrence.patient_id == patient.id, Occurrence.kind == "medication",
                                                    Occurrence.scheduled_for_utc >= week_ago,
                                                    Occurrence.scheduled_for_utc <= now, Occurrence.status != "cancelled")))
    taken = sum(1 for o in meds if o.status == "reported_taken")
    upcoming = describe_occurrences(db, [o for o in today if o.scheduled_for_utc >= now and o.status == "scheduled"][:6])
    devices = db.scalars(select(Device).where(Device.patient_id == patient.id, Device.revoked_at.is_(None))).all()
    return {
        "today_reminders": len(today),
        "pending": len(pending),
        "unusual_events": len(unusual) + len(sos_today),
        "medication_reported_taken_7d": {"reported_taken": taken, "due": len(meds),
                                          "percent": round(100 * taken / len(meds)) if meds else None},
        # Only what has already happened; future reminders belong to "upcoming".
        "recent_activity": [i for i in reversed(timeline(db, patient)["items"]) if datetime.fromisoformat(i["at"]) <= now][:8],
        "upcoming": upcoming,
        "devices": {"total": len(devices),
                    "online": sum(1 for d in devices if d.last_seen_at and now - d.last_seen_at < timedelta(minutes=5))},
    }


def daily_series(db: Session, patient: Patient, days: int) -> dict[str, Any]:
    tz = ZoneInfo(patient.timezone)
    today = utcnow().astimezone(tz).date()
    series = []
    for i in range(days - 1, -1, -1):
        d = today - timedelta(days=i)
        start, end = local_day_bounds(patient.timezone, d.isoformat())
        occs = db.scalars(select(Occurrence).where(Occurrence.patient_id == patient.id, Occurrence.scheduled_for_utc >= start,
                                                   Occurrence.scheduled_for_utc < end, Occurrence.status != "cancelled")).all()
        turns = db.scalars(select(ConversationTurn).where(ConversationTurn.patient_id == patient.id,
                                                          ConversationTurn.created_at >= start, ConversationTurn.created_at < end)).all()
        views = db.scalars(select(ActivityEvent).where(ActivityEvent.patient_id == patient.id,
                                                       ActivityEvent.type.in_(("memory_viewed", "memory_played")),
                                                       ActivityEvent.occurred_at_utc >= start, ActivityEvent.occurred_at_utc < end)).all()
        series.append({
            "date": d.isoformat(),
            "reminders_due": sum(1 for o in occs if o.scheduled_for_utc <= utcnow()),
            "confirmed": sum(1 for o in occs if o.status in ("acknowledged", "reported_taken", "completed")),
            "missed": sum(1 for o in occs if o.status == "missed"),
            "unknown": sum(1 for o in occs if o.status == "unknown"),
            "voice_turns": len(turns),
            "memory_sessions": len(views),
        })
    obs = db.scalars(select(Observation).where(Observation.patient_id == patient.id,
                                               Observation.observed_at >= utcnow() - timedelta(days=days))).all()
    return {"days": series, "observation_labels": dict(Counter(o.label for o in obs)),
            "observation_label_note": "Counts of labels caregivers chose when writing notes. Not an AI assessment."}


def iso_week(d: date) -> str:
    y, w, _ = d.isocalendar()
    return f"{y}-W{w:02d}"


def build_weekly(db: Session, patient: Patient, week: str) -> dict[str, Any]:
    year, wk = week.split("-W")
    monday = date.fromisocalendar(int(year), int(wk), 1)
    tz = ZoneInfo(patient.timezone)
    start = datetime(monday.year, monday.month, monday.day, tzinfo=tz).astimezone(ZoneInfo("UTC"))
    end = start + timedelta(days=7)
    occs = db.scalars(select(Occurrence).where(Occurrence.patient_id == patient.id, Occurrence.scheduled_for_utc >= start,
                                               Occurrence.scheduled_for_utc < end, Occurrence.status != "cancelled")).all()
    by_kind: dict[str, dict[str, int]] = {}
    for o in occs:
        k = by_kind.setdefault(o.kind, Counter())  # type: ignore[arg-type]
        k[o.status] += 1
        k["total"] += 1
    completion = {}
    for kind, c in by_kind.items():
        done = c.get("reported_taken", 0) + c.get("completed", 0) + c.get("acknowledged", 0)
        completion[kind] = {"total": c["total"], "confirmed": done, "missed": c.get("missed", 0),
                            "unknown": c.get("unknown", 0), "reported_not_taken": c.get("reported_not_taken", 0),
                            "rate_percent": round(100 * done / c["total"]) if c["total"] else None}
    views = Counter(a.payload.get("memory_id") for a in db.scalars(select(ActivityEvent).where(
        ActivityEvent.patient_id == patient.id, ActivityEvent.type.in_(("memory_viewed", "memory_played")),
        ActivityEvent.occurred_at_utc >= start, ActivityEvent.occurred_at_utc < end)) if a.payload.get("memory_id"))
    top = []
    for mid, n in views.most_common(5):
        m = db.get(Memory, mid)
        if m:
            top.append({"memory_id": mid, "title": m.title, "count": n})
    sessions = db.scalars(select(ConversationSession).where(ConversationSession.patient_id == patient.id,
                                                            ConversationSession.started_at >= start,
                                                            ConversationSession.started_at < end)).all()
    turns = db.scalars(select(ConversationTurn).where(ConversationTurn.patient_id == patient.id,
                                                      ConversationTurn.created_at >= start, ConversationTurn.created_at < end)).all()
    sos = db.scalars(select(SOSEvent).where(SOSEvent.patient_id == patient.id, SOSEvent.received_at >= start,
                                            SOSEvent.received_at < end)).all()
    return {
        "week": week, "from_local": monday.isoformat(), "to_local": (monday + timedelta(days=6)).isoformat(),
        "completion_by_kind": completion,
        "most_viewed_memories": top,
        "conversation": {"sessions": len([s for s in sessions if any(t.session_id == s.id for t in turns)]),
                         "turns": len(turns)},
        "sos_events": len(sos),
        "notes": ["'Confirmed' counts acknowledgements, patient reports and completions recorded by the device. "
                  "An acknowledgement is not a report that medicine was taken.",
                  "'Unknown' means the device sent no information; 'missed' means the reminder played with no response."],
    }


def weekly_report(db: Session, patient: Patient, week: str | None = None, regenerate: bool = False) -> dict[str, Any]:
    tz = ZoneInfo(patient.timezone)
    week = week or iso_week(utcnow().astimezone(tz).date())
    row = db.scalar(select(WeeklyReport).where(WeeklyReport.patient_id == patient.id, WeeklyReport.week == week))
    current = week == iso_week(utcnow().astimezone(tz).date())
    if row is None or regenerate or current:
        content = build_weekly(db, patient, week)
        if row is None:
            row = WeeklyReport(patient_id=patient.id, week=week, content=content)
            db.add(row)
        else:
            row.content, row.generated_at = content, utcnow()
        db.commit()
    return {**row.content, "generated_at": row.generated_at.isoformat()}
