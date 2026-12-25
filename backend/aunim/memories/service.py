"""Memory vault service: serialization, patient-facing queries and retrieval (T3.6).

Patient-facing and companion-facing queries only ever return verified, non-archived memories (T3.1, INV-10)."""

from __future__ import annotations

import re
from typing import Any

from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.ai_gateway.language import names_match, phonetic_key, text_mentions, words
from aunim.family.models import FamilyMember
from aunim.media.models import Media
from aunim.media.service import describe
from aunim.memories.models import Memory, MemoryMedia, MemoryPerson, MemoryTag


def normalise_tag(tag: str) -> str:
    return phonetic_key(tag.strip()) or tag.strip().lower()


def serialize_memory(db: Session, m: Memory, include_drafts: bool = False) -> dict[str, Any]:
    people = db.execute(
        select(FamilyMember).join(MemoryPerson, MemoryPerson.family_member_id == FamilyMember.id)
        .where(MemoryPerson.memory_id == m.id)
    ).scalars().all()
    tags = db.scalars(select(MemoryTag.tag).where(MemoryTag.memory_id == m.id)).all()
    media_rows = db.execute(
        select(Media, MemoryMedia.role).join(MemoryMedia, MemoryMedia.media_id == Media.id).where(MemoryMedia.memory_id == m.id)
    ).all()
    media = [{**d, "role": role} for med, role in media_rows if (d := describe(med))]
    order = {"primary": 0, "supporting": 1, "narration": 2}
    media.sort(key=lambda x: order.get(str(x["role"]), 3))
    out: dict[str, Any] = {
        "id": m.id, "title": m.title, "story": m.story, "category": m.category, "year_approx": m.year_approx,
        "year_from": m.year_from, "year_to": m.year_to, "place": m.place, "photo_description": m.photo_description,
        "photo_description_source": m.photo_description_source, "pinned": m.pinned, "safe_topic": m.safe_topic,
        "nfc_tag_id": m.nfc_tag_id, "source": m.source, "verification": m.verification,
        "approved_by": m.approved_by, "approved_at": m.approved_at.isoformat() if m.approved_at else None,
        "people": [{"id": p.id, "name": p.name, "relationship": p.relationship} for p in people],
        "tags": list(tags), "media": media, "archived": m.archived_at is not None,
        "created_by": m.created_by, "created_at": m.created_at.isoformat(), "updated_at": m.updated_at.isoformat(),
    }
    return out


def patient_visible(db: Session, patient_id: str) -> list[Memory]:
    return list(db.scalars(
        select(Memory).where(Memory.patient_id == patient_id, Memory.verification == "verified", Memory.archived_at.is_(None))
        .order_by(Memory.pinned.desc(), Memory.updated_at.desc())
    ))


_YEAR = re.compile(r"\b(19\d{2}|20\d{2})\b")
_STOP = {"the", "a", "an", "about", "tell", "me", "my", "of", "and", "pathi", "sollu", "sollunga", "please", "story",
         "remember", "do", "you", "i", "what", "when", "was", "is", "nyabagam", "irukka", "ennoda", "enga", "en"}
# Bilingual concept aliases for common memory topics (structured match across languages).
CONCEPTS: dict[str, set[str]] = {
    "wedding": {"wedding", "marriage", "married", "kalyanam", "kalyaanam", "kalyanum", "கல்யாணம்", "திருமணம்"},
    "temple": {"temple", "kovil", "koil", "கோயில்", "கோவில்"},
    "school": {"school", "pallikoodam", "palli", "பள்ளி", "பள்ளிக்கூடம்"},
    "festival": {"festival", "pongal", "deepavali", "diwali", "பொங்கல்", "தீபாவளி", "pandigai", "பண்டிகை"},
    "travel": {"trip", "travel", "tour", "payanam", "பயணம்", "ooru", "ஊர்"},
    "childhood": {"childhood", "child", "chinna", "kuzhandhai", "சின்ன", "சிறு", "குழந்தை"},
    "work": {"work", "job", "office", "velai", "வேலை"},
    "home": {"home", "house", "veedu", "வீடு"},
}


def _concepts(text: str) -> set[str]:
    toks = {t.lower() for t in words(text)}
    return {c for c, aliases in CONCEPTS.items() if toks & aliases or any(a in text for a in aliases if not a.isascii())}


def retrieve(db: Session, patient_id: str, utterance: str, limit: int = 3) -> list[tuple[Memory, float, list[str]]]:
    """Rank approved memories by structured matches: people (cross-script), tags, concepts, years, title words."""
    family = db.scalars(select(FamilyMember).where(FamilyMember.patient_id == patient_id, FamilyMember.archived_at.is_(None))).all()
    mentioned = {f.id for f in family if any(text_mentions(utterance, n) for n in [f.name, *(f.aliases or [])])}
    years = {int(y) for y in _YEAR.findall(utterance)}
    concepts = _concepts(utterance)
    utt_keys = {phonetic_key(w) for w in words(utterance) if w.lower() not in _STOP and len(w) > 2}
    results: list[tuple[Memory, float, list[str]]] = []
    for m in patient_visible(db, patient_id):
        score, why = 0.0, []
        people = set(db.scalars(select(MemoryPerson.family_member_id).where(MemoryPerson.memory_id == m.id)))
        if mentioned & people:
            score += 3.0 * len(mentioned & people)
            why.append("person")
        tags = db.scalars(select(MemoryTag).where(MemoryTag.memory_id == m.id)).all()
        tag_keys = {t.tag_norm for t in tags}
        if utt_keys & tag_keys:
            score += 2.0 * len(utt_keys & tag_keys)
            why.append("tag")
        mem_text = " ".join(filter(None, [m.title, m.category, m.place, *(t.tag for t in tags)]))
        if concepts & (_concepts(mem_text) | ({m.category} if m.category in CONCEPTS else set())):
            score += 2.5
            why.append("topic")
        if years and (m.year_approx in years or any((m.year_from or 0) <= y <= (m.year_to or 0) for y in years)):
            score += 2.0
            why.append("year")
        title_keys = {phonetic_key(w) for w in words(m.title) if len(w) > 2 and w.lower() not in _STOP}
        if utt_keys & title_keys:
            score += 1.0 * len(utt_keys & title_keys)
            why.append("title")
        if m.place and any(names_match(w, m.place) for w in words(utterance)):
            score += 1.5
            why.append("place")
        if score > 0:
            results.append((m, score, why))
    results.sort(key=lambda r: (-r[1], -r[0].updated_at.timestamp()))
    return results[:limit]


def set_tags(db: Session, memory_id: str, tags: list[str]) -> None:
    db.query(MemoryTag).filter(MemoryTag.memory_id == memory_id).delete()
    seen: set[str] = set()
    for t in tags:
        t = t.strip()[:64]
        if t and t.lower() not in seen:
            seen.add(t.lower())
            db.add(MemoryTag(memory_id=memory_id, tag=t, tag_norm=normalise_tag(t)))


def set_people(db: Session, memory_id: str, people_ids: list[str]) -> None:
    db.query(MemoryPerson).filter(MemoryPerson.memory_id == memory_id).delete()
    for pid in dict.fromkeys(people_ids):
        db.add(MemoryPerson(memory_id=memory_id, family_member_id=pid))


def set_media(db: Session, memory_id: str, items: list[tuple[str, str]]) -> None:
    db.query(MemoryMedia).filter(MemoryMedia.memory_id == memory_id).delete()
    seen: set[str] = set()
    for media_id, role in items:
        if media_id not in seen:
            seen.add(media_id)
            db.add(MemoryMedia(memory_id=memory_id, media_id=media_id, role=role))
