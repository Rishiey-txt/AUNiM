"""Intent-specific context packs (D2.4.4, INV-14). Only verified, non-archived records; never AI drafts (INV-10)."""

from __future__ import annotations

from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.activity.models import MealEntry
from aunim.ai_gateway.language import text_mentions
from aunim.ai_gateway.validators import PackFacts
from aunim.core.clock import utcnow
from aunim.family.models import FamilyMember
from aunim.memories.models import Memory, MemoryMedia
from aunim.memories.service import retrieve, serialize_memory
from aunim.patients.models import Patient
from aunim.scheduling.models import Occurrence
from aunim.scheduling.service import describe_occurrences, local_day_bounds

PACK_VERSION = "cp-1"


@dataclass
class ContextPack:
    intent: str
    records: list[dict[str, Any]] = field(default_factory=list)
    items: list[dict[str, Any]] = field(default_factory=list)  # composer-ready rows
    allowed_names: set[str] = field(default_factory=set)

    @property
    def ids(self) -> set[str]:
        return {r["id"] for r in self.records}

    def facts(self, all_family_names: set[str]) -> PackFacts:
        text = " ".join(" ".join(str(v) for v in r["fields"].values() if v is not None) for r in self.records)
        return PackFacts(allowed_names=self.allowed_names, all_family_names=all_family_names, allowed_text=text)


def verified_family(db: Session, patient_id: str) -> list[FamilyMember]:
    return list(db.scalars(select(FamilyMember).where(FamilyMember.patient_id == patient_id, FamilyMember.archived_at.is_(None),
                                                      FamilyMember.verification == "verified")))


def mentioned_family(family: list[FamilyMember], text: str) -> list[FamilyMember]:
    return [f for f in family if any(text_mentions(text, n) for n in [f.name, *(f.aliases or [])])]


def _family_record(f: FamilyMember) -> dict[str, Any]:
    return {"id": f.id, "type": "family_member", "verified": True,
            "fields": {"name": f.name, "relationship": f.relationship, "aliases": ", ".join(f.aliases or [])}}


def _local(dt: datetime, tz: str) -> datetime:
    return dt.astimezone(ZoneInfo(tz))


def upcoming_occurrences(db: Session, patient: Patient, kind: str | None, limit: int, horizon_days: int = 2) -> list[dict[str, Any]]:
    now = utcnow()
    q = select(Occurrence).where(Occurrence.patient_id == patient.id, Occurrence.scheduled_for_utc >= now - timedelta(minutes=5),
                                 Occurrence.scheduled_for_utc <= now + timedelta(days=horizon_days),
                                 Occurrence.status.in_(("scheduled", "triggered", "snoozed")))
    if kind:
        q = q.where(Occurrence.kind == kind)
    occs = list(db.scalars(q.order_by(Occurrence.scheduled_for_utc).limit(limit)))
    out = []
    for d in describe_occurrences(db, occs):
        d["local"] = _local(datetime.fromisoformat(d["scheduled_for_utc"]), patient.timezone)
        out.append(d)
    return out


def pack_schedule(db: Session, patient: Patient) -> ContextPack:
    start, end = local_day_bounds(patient.timezone)
    items = [i for i in upcoming_occurrences(db, patient, None, 12, 1) if i["local"] < _local(end, patient.timezone)]
    events = [i for i in upcoming_occurrences(db, patient, "event", 2, 14)]
    for e in events:
        if e["id"] not in {i["id"] for i in items}:
            items.append(e)
    items.sort(key=lambda i: i["local"])
    p = ContextPack("schedule_question", items=items)
    p.records = [{"id": i["id"], "type": f"{i['kind']}_occurrence", "verified": True,
                  "fields": {"title": i.get("title"), "local_time": i["local"].strftime("%Y-%m-%d %H:%M"), "status": i["status"]}}
                 for i in items]
    return p


def pack_medication(db: Session, patient: Patient) -> ContextPack:
    items = upcoming_occurrences(db, patient, "medication", 3, 2)
    p = ContextPack("medication_question", items=[{**i, "name": i.get("title", "")} for i in items])
    p.records = [{"id": i["id"], "type": "medication_occurrence", "verified": True,
                  "fields": {"name": i.get("title"), "dosage_text": i.get("dosage_text"),
                             "instructions_text": i.get("instructions_text"), "local_time": i["local"].strftime("%H:%M")}}
                 for i in items]
    return p


def pack_meals(db: Session, patient: Patient) -> ContextPack:
    start, end = local_day_bounds(patient.timezone)
    rows = db.scalars(select(MealEntry).where(MealEntry.patient_id == patient.id, MealEntry.occurred_at_utc >= start,
                                              MealEntry.occurred_at_utc < end).order_by(MealEntry.occurred_at_utc)).all()
    p = ContextPack("meal_question", items=[{"id": m.id, "meal": m.meal, "description": m.description} for m in rows])
    p.records = [{"id": m.id, "type": "meal_entry", "verified": True, "fields": {"meal": m.meal, "description": m.description}}
                 for m in rows]
    return p


def pack_person(db: Session, patient: Patient, members: list[FamilyMember]) -> ContextPack:
    p = ContextPack("person_question")
    for f in members[:2]:
        p.records.append(_family_record(f))
        p.allowed_names |= {f.name, *(f.aliases or [])}
        events = [e for e in upcoming_occurrences(db, patient, "event", 10, 30)
                  if e.get("family_member_id") == f.id or text_mentions(e.get("title") or "", f.name)][:2]
        p.items.append({"member": {"id": f.id, "name": f.name, "relationship": f.relationship}, "events": events})
        for e in events:
            p.records.append({"id": e["id"], "type": "calendar_event", "verified": True,
                              "fields": {"title": e.get("title"), "kind": e.get("event_kind"),
                                         "starts_at_local": e["local"].strftime("%Y-%m-%d %H:%M")}})
    return p


def pack_memory(db: Session, patient: Patient, text: str, fixed_memory_id: str | None = None) -> ContextPack:
    p = ContextPack("memory_request")
    if fixed_memory_id:
        m = db.get(Memory, fixed_memory_id)
        mems = [m] if m and m.patient_id == patient.id and m.verification == "verified" and not m.archived_at else []
    else:
        mems = [m for m, _, _ in retrieve(db, patient.id, text, limit=3)]
    for m in mems:
        d = serialize_memory(db, m)
        narration = db.scalar(select(MemoryMedia.media_id).where(MemoryMedia.memory_id == m.id, MemoryMedia.role == "narration"))
        fields = {"title": m.title, "story": m.story, "year": m.year_approx, "place": m.place,
                  "people": ", ".join(f"{x['name']} ({x['relationship']})" for x in d["people"]),
                  "photo_description": m.photo_description}
        p.records.append({"id": m.id, "type": "memory", "verified": True, "fields": fields})
        p.items.append({**d, "narration_media_id": narration})
        p.allowed_names |= {x["name"] for x in d["people"]}
    return p


def pack_smalltalk(db: Session, patient: Patient) -> ContextPack:
    p = ContextPack("smalltalk")
    name = patient.preferred_name or patient.display_name
    p.records.append({"id": patient.id, "type": "patient", "verified": True, "fields": {"preferred_name": name}})
    p.allowed_names.add(name)
    return p


def pack_reminder(db: Session, patient: Patient, occurrence_id: str | None) -> tuple[ContextPack, dict[str, Any] | None]:
    p = ContextPack("reminder_response")
    if not occurrence_id:
        return p, None
    occ = db.get(Occurrence, occurrence_id)
    if occ is None or occ.patient_id != patient.id:
        return p, None
    d = describe_occurrences(db, [occ])[0]
    p.records.append({"id": occ.id, "type": f"{occ.kind}_occurrence", "verified": True,
                      "fields": {"title": d.get("title"), "status": occ.status}})
    return p, d
