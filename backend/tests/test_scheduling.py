"""Scheduling engine: reducer properties, generator (incl. DST), versioned edits, follow-up and the job runner."""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from fastapi.testclient import TestClient
from hypothesis import given, settings
from hypothesis import strategies as st
from sqlalchemy import select

from aunim.scheduling.generator import expand
from aunim.scheduling.models import Job, Occurrence, Schedule
from aunim.scheduling.reducer import DEVICE_EVENTS, Event, reduce_events
from aunim.worker import runner

T0 = datetime(2026, 11, 2, 3, 0, tzinfo=UTC)
event_st = st.builds(
    lambda t, m, i: Event(t, T0 + timedelta(minutes=m), f"e{i:04d}"),
    st.sampled_from(sorted(DEVICE_EVENTS | {"server_unknown", "server_cancelled"})),
    st.integers(0, 120),
    st.integers(0, 9999),
)


@settings(max_examples=300, deadline=None)
@given(st.lists(event_st, max_size=8, unique_by=lambda e: e.event_id), st.sampled_from(["medication", "routine", "event"]),
       st.randoms())
def test_reducer_is_permutation_invariant(events: list[Event], kind: str, rnd: Any) -> None:
    shuffled = list(events)
    rnd.shuffle(shuffled)
    assert reduce_events(kind, events) == reduce_events(kind, shuffled)


@settings(max_examples=300, deadline=None)
@given(st.lists(event_st, max_size=8, unique_by=lambda e: e.event_id))
def test_reducer_never_reports_taken_without_report_event(events: list[Event]) -> None:
    events = [e for e in events if e.type != "report_taken"]
    assert reduce_events("medication", events).status != "reported_taken"


def test_reducer_transitions() -> None:
    e = lambda t, m: Event(t, T0 + timedelta(minutes=m), f"{t}{m}")  # noqa: E731
    assert reduce_events("medication", []).status == "scheduled"
    assert reduce_events("medication", [e("fired", 0), e("snoozed", 1), e("fired", 11)]).status == "triggered"
    assert reduce_events("medication", [e("fired", 0), e("snoozed", 1)]).snooze_count == 1
    assert reduce_events("routine", [e("fired", 0), e("acknowledged", 1), e("completed", 2)]).status == "completed"
    assert reduce_events("medication", [e("fired", 0), e("missed", 30)]).status == "missed"
    assert reduce_events("medication", [e("server_unknown", 30)]).status == "unknown"
    late = reduce_events("medication", [e("server_unknown", 30), e("acknowledged", 40)])
    assert late.status == "acknowledged" and late.late
    assert reduce_events("medication", [e("server_cancelled", 0), e("fired", 5)]).status == "cancelled"
    assert reduce_events("medication", [e("fired_late", 0)]).fired_late


def test_late_evidence_received_after_unknown_is_flagged() -> None:
    fired = Event("fired", T0, "a", received_at=T0 + timedelta(hours=2))
    unknown = Event("server_unknown", T0 + timedelta(minutes=30), "b", received_at=T0 + timedelta(minutes=30))
    s = reduce_events("medication", [fired, unknown])
    assert s.status == "triggered" and s.late


def test_generator_daily_local_time_across_dst() -> None:
    # America/New_York leaves DST on 2026-11-01; 08:00 local must stay 08:00 local.
    start = datetime(2026, 10, 30, 0, 0, tzinfo=UTC)
    out = expand("FREQ=DAILY", "2026-10-30T08:00", "America/New_York", start, start + timedelta(days=4))
    local = [o.astimezone(ZoneInfo("America/New_York")) for o in out]
    assert [d.hour for d in local] == [8, 8, 8, 8]
    assert {o.hour for o in out} == {12, 13}  # UTC offset changes, wall time does not


def test_generator_ist_and_until() -> None:
    start = datetime(2026, 11, 1, 0, 0, tzinfo=UTC)
    out = expand("FREQ=DAILY", "2026-11-01T08:30", "Asia/Kolkata", start, start + timedelta(days=10), "2026-11-03T23:59")
    assert len(out) == 3 and all(o.astimezone(ZoneInfo("Asia/Kolkata")).strftime("%H:%M") == "08:30" for o in out)


def test_one_off_event_without_rrule() -> None:
    start = datetime(2026, 11, 1, tzinfo=UTC)
    assert len(expand(None, "2026-11-05T17:00", "Asia/Kolkata", start, start + timedelta(days=14))) == 1


def _create_med(client: TestClient, h: dict[str, str], pid: str, time: str) -> dict[str, Any]:
    r = client.post(f"/v1/patients/{pid}/medications", headers=h, json={
        "name": "Metformin", "dosage_text": "500 mg", "instructions_text": "after breakfast",
        "repeat": {"times": [time], "rrule": "FREQ=DAILY", "start_date": "2026-11-02"}})
    assert r.status_code == 201, r.text
    return dict(r.json())


def test_daily_0830_creates_14_day_horizon(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    med = _create_med(client, setup["h"], setup["pid"], "08:30")  # 08:30 IST already passed at 09:30 IST
    n = len(db.scalars(select(Occurrence).where(Occurrence.schedule_id == med["schedules"][0]["id"])).all())
    assert n == 14


def test_generation_is_idempotent(client: TestClient, setup: dict[str, Any], db: Any, clock: Any) -> None:
    med = _create_med(client, setup["h"], setup["pid"], "20:00")
    s = db.get(Schedule, med["schedules"][0]["id"])
    before = len(db.scalars(select(Occurrence).where(Occurrence.schedule_id == s.id)).all())
    runner.generate_horizon(db, clock.now())
    runner.generate_horizon(db, clock.now())
    assert len(db.scalars(select(Occurrence).where(Occurrence.schedule_id == s.id)).all()) == before


def test_edit_time_cancels_future_and_keeps_past(client: TestClient, setup: dict[str, Any], db: Any, clock: Any) -> None:
    h, pid = setup["h"], setup["pid"]
    med = _create_med(client, h, pid, "08:00")
    sid = med["schedules"][0]["id"]
    clock.advance(timedelta(days=1))  # yesterday's 08:00 is now in the past
    r = client.patch(f"/v1/patients/{pid}/medications/{med['id']}", headers=h,
                     json={"repeat": {"times": ["08:30"], "rrule": "FREQ=DAILY", "start_date": "2026-11-02"}})
    assert r.status_code == 200, r.text
    db.expire_all()
    occs = db.scalars(select(Occurrence)).all()
    now = clock.now()
    old = [o for o in occs if o.schedule_id == sid]
    assert all(o.status == "cancelled" for o in old if o.scheduled_for_utc > now)
    assert any(o.status != "cancelled" for o in old if o.scheduled_for_utc <= now)  # history untouched
    new = [o for o in occs if o.schedule_id != sid and o.kind == "medication" and o.patient_id == pid]
    assert new and all(o.scheduled_for_utc.astimezone(ZoneInfo("Asia/Kolkata")).strftime("%H:%M") == "08:30" for o in new)
    pull = client.get("/v1/sync/pull", params={"cursor": 0}, headers=setup["d"]).json()
    assert any(o["status"] == "cancelled" for o in pull["occurrences"]["items"]) or pull["tombstones"] is not None


def test_pause_and_resume(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    h, pid = setup["h"], setup["pid"]
    med = _create_med(client, h, pid, "21:00")
    client.post(f"/v1/patients/{pid}/medications/{med['id']}/pause", headers=h)
    db.expire_all()
    occs = db.scalars(select(Occurrence).where(Occurrence.schedule_id == med["schedules"][0]["id"])).all()
    assert all(o.status == "cancelled" for o in occs)
    client.post(f"/v1/patients/{pid}/medications/{med['id']}/resume", headers=h)
    db.expire_all()
    occs = db.scalars(select(Occurrence).where(Occurrence.schedule_id == med["schedules"][0]["id"])).all()
    assert all(o.status == "scheduled" for o in occs)


def test_followup_marks_unknown_and_escalates_once(client: TestClient, setup: dict[str, Any], db: Any, clock: Any) -> None:
    h, pid = setup["h"], setup["pid"]
    r = client.post(f"/v1/patients/{pid}/medications", headers=h, json={
        "name": "BP", "dosage_text": "1 tablet", "repeat": {"times": ["10:00"], "start_date": "2026-11-02"},
        "reminders": {"followup_window_min": 30, "escalate_on_unconfirmed": True}})
    sid = r.json()["schedules"][0]["id"]
    clock.advance(timedelta(hours=1, minutes=5))  # 10:35 IST
    runner.followup_check(db, clock.now())
    runner.followup_check(db, clock.now())
    occ = db.scalars(select(Occurrence).where(Occurrence.schedule_id == sid).order_by(Occurrence.scheduled_for_utc)).first()
    assert occ.status == "unknown"
    inbox = client.get("/v1/notifications/inbox", headers=h).json()
    assert len([n for n in inbox if n["kind"] == "reminder_unconfirmed"]) == 1
    # Late device evidence amends `unknown` and is flagged late.
    now = clock.now().isoformat()
    ev = {"event_id": str(uuid.uuid4()), "type": "reminder.acknowledged", "occurred_at_device": now,
          "occurred_at_utc_estimate": now, "payload": {"occurrence_id": occ.id}}
    out = client.post("/v1/sync/events", json={"device_clock_utc": now, "events": [ev]}, headers=setup["d"]).json()
    assert out["occurrences"][0]["status"] == "acknowledged" and out["occurrences"][0]["late"] is True


def test_job_claim_is_exclusive(db: Any, clock: Any) -> None:
    from aunim.core.db import session_factory

    runner.enqueue(db, "followup_check", clock.now() - timedelta(seconds=1), dedupe_key=f"t:{uuid.uuid4()}")
    db.commit()
    a, b = session_factory()(), session_factory()()
    claimed = [j for j in (runner.claim(a, clock.now()), runner.claim(b, clock.now())) if j is not None]
    ids = [j.id for j in claimed]
    assert len(ids) == len(set(ids))
    for j in claimed:
        a.merge(Job(id=j.id, done_at=clock.now()))
    a.commit()
    a.close()
    b.close()
