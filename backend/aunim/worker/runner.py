"""DB-backed job runner (ADR-001). Jobs are claimed with SELECT ... FOR UPDATE SKIP LOCKED on PostgreSQL and with an
atomic conditional UPDATE on SQLite, so two workers never run the same job. Periodic jobs re-enqueue themselves
under a dedupe key per time slot."""

from __future__ import annotations

import os
import socket
import threading
import time
import traceback
from collections.abc import Callable
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from aunim.activity.service import iso_week, weekly_report
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.db import is_postgres, session_factory
from aunim.core.ids import uuid7
from aunim.core.logging import log
from aunim.notifications import service as notifications
from aunim.patients.models import Patient
from aunim.scheduling import service as scheduling
from aunim.scheduling.models import Job, Occurrence, ReminderEvent, Schedule
from aunim.sos import service as sos

WORKER_ID = f"{socket.gethostname()}:{os.getpid()}"
PERIODIC: dict[str, int] = {  # kind -> interval seconds
    "conversation_cleanup": 3600,
    "generate_horizon": 3600,
    "followup_check": 60,
    "sos_escalation": 20,
    "weekly_reports": 6 * 3600,
}


def enqueue(db: Session, kind: str, run_at: datetime, payload: dict[str, object] | None = None, dedupe_key: str | None = None) -> bool:
    try:
        with db.begin_nested():
            db.add(Job(id=uuid7(), kind=kind, run_at=run_at, payload=payload or {}, dedupe_key=dedupe_key))
            db.flush()
        return True
    except IntegrityError:
        return False


def ensure_periodic(db: Session, now: datetime) -> None:
    for kind, every in PERIODIC.items():
        slot = int(now.timestamp()) // every
        enqueue(db, kind, datetime.fromtimestamp(slot * every, tz=now.tzinfo), dedupe_key=f"{kind}:{slot}")
    db.commit()


def claim(db: Session, now: datetime) -> Job | None:
    q = (select(Job).where(Job.done_at.is_(None), Job.locked_by.is_(None), Job.run_at <= now)
         .order_by(Job.run_at).limit(1))
    if is_postgres():
        job = db.scalar(q.with_for_update(skip_locked=True))
        if job is None:
            return None
        job.locked_by, job.locked_at = WORKER_ID, now
        db.commit()
        return job
    job = db.scalar(q)
    if job is None:
        return None
    res = db.execute(update(Job).where(Job.id == job.id, Job.locked_by.is_(None)).values(locked_by=WORKER_ID, locked_at=now))
    db.commit()
    if res.rowcount != 1:  # type: ignore[attr-defined]
        return None
    db.refresh(job)
    return job


# --- job handlers ------------------------------------------------------------------------------------------------


def generate_horizon(db: Session, now: datetime) -> int:
    n = 0
    for s in db.scalars(select(Schedule).where(Schedule.paused_at.is_(None), Schedule.ended_at.is_(None))):
        n += scheduling.generate(db, s, now)
    db.commit()
    return n


def followup_check(db: Session, now: datetime) -> int:
    """No device evidence by due + follow-up window => `unknown` (server verdict), escalate once if configured."""
    n = 0
    rows = db.execute(select(Occurrence, Schedule).join(Schedule, Schedule.id == Occurrence.schedule_id)
                      .where(Occurrence.status == "scheduled", Occurrence.scheduled_for_utc <= now - timedelta(minutes=5))).all()
    for occ, s in rows:
        deadline = occ.scheduled_for_utc + timedelta(minutes=s.followup_window_min)
        if deadline > now:
            continue
        has_device = db.scalar(select(ReminderEvent.id).where(ReminderEvent.occurrence_id == occ.id, ReminderEvent.device_id.is_not(None)))
        if has_device:
            continue
        db.add(ReminderEvent(occurrence_id=occ.id, device_id=None, event_id=uuid7(), type="server_unknown", occurred_at_utc=deadline))
        db.flush()
        scheduling.apply_events(db, occ)
        n += 1
        if s.escalate_on_unconfirmed:
            _escalate(db, occ, s, "reminder_unconfirmed", "no information from the patient's device")
    for occ, s in db.execute(select(Occurrence, Schedule).join(Schedule, Schedule.id == Occurrence.schedule_id)
                             .where(Occurrence.status.in_(("missed", "reported_not_taken")), Occurrence.escalated_at.is_(None),
                                    Schedule.escalate_on_unconfirmed.is_(True))).all():
        _escalate(db, occ, s, "reminder_missed",
                  "the reminder played but nobody responded" if occ.status == "missed" else "the patient reported not taking it")
    db.commit()
    return n


def _escalate(db: Session, occ: Occurrence, s: Schedule, kind: str, why: str) -> None:
    if occ.escalated_at is not None:
        return
    p = db.get(Patient, occ.patient_id)
    if p is None:
        return
    title = scheduling.describe_occurrences(db, [occ])[0].get("title", occ.kind)
    local = occ.scheduled_for_utc.astimezone(ZoneInfo(p.timezone)).strftime("%I:%M %p")
    notifications.notify(db, patient_id=p.id, kind=kind, priority="high",
                         title=f"{title} at {local} — please check on {p.preferred_name or p.display_name}",
                         body=f"{title} ({local}): {why}.", ref_type="occurrence", ref_id=occ.id, occurrence_id=occ.id,
                         dedupe_key=f"esc:{occ.id}")
    occ.escalated_at = utcnow()


def sos_escalation(db: Session, now: datetime) -> int:
    n = sos.escalate_due(db, now)
    db.commit()
    return n


def weekly_reports(db: Session, now: datetime) -> int:
    n = 0
    for p in db.scalars(select(Patient)):
        local = now.astimezone(ZoneInfo(p.timezone)).date()
        weekly_report(db, p, iso_week(local - timedelta(days=7)))  # finalise last week (idempotent)
        n += 1
    return n


def conversation_cleanup(db: Session, now: datetime) -> int:
    from aunim.conversation.memory import cleanup
    cleanup(db)
    return 0


HANDLERS: dict[str, Callable[[Session, datetime], int]] = {
    "generate_horizon": generate_horizon,
    "followup_check": followup_check,
    "sos_escalation": sos_escalation,
    "weekly_reports": weekly_reports,
    "conversation_cleanup": conversation_cleanup,
}


def run_once(db: Session, now: datetime | None = None, max_jobs: int = 50) -> int:
    now = now or utcnow()
    ensure_periodic(db, now)
    ran = 0
    while ran < max_jobs:
        job = claim(db, now)
        if job is None:
            break
        handler = HANDLERS.get(job.kind)
        try:
            if handler is None:
                raise RuntimeError(f"no handler for {job.kind}")
            count = handler(db, now)
            job.done_at = utcnow()
            log("job.done", job_id=job.id, job_kind=job.kind, count=count)
        except Exception as exc:  # noqa: BLE001 - a failing job must not kill the worker
            db.rollback()
            job = db.get(Job, job.id)
            assert job is not None
            job.attempts += 1
            job.last_error = "".join(traceback.format_exception_only(type(exc), exc))[:500]
            job.locked_by = None
            job.run_at = now + timedelta(seconds=min(300, 10 * 2 ** job.attempts))
            if job.attempts >= 5:
                job.done_at = utcnow()
            log("job.failed", job_id=job.id, job_kind=job.kind, attempt=job.attempts, error_code=type(exc).__name__)
        db.commit()
        ran += 1
    return ran


class WorkerThread(threading.Thread):
    def __init__(self) -> None:
        super().__init__(daemon=True, name="aunim-worker")
        self._stop = threading.Event()

    def run(self) -> None:
        log("worker.started")
        while not self._stop.is_set():
            db = session_factory()()
            try:
                run_once(db)
            except Exception as exc:  # noqa: BLE001
                log("worker.loop_error", error_code=type(exc).__name__)
            finally:
                db.close()
            self._stop.wait(get_settings().worker_poll_seconds)

    def stop(self) -> None:
        self._stop.set()


def main() -> None:
    from aunim.core.logging import configure_logging
    from aunim.main import init_db

    configure_logging()
    init_db()
    w = WorkerThread()
    w.start()
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        w.stop()


if __name__ == "__main__":
    main()
