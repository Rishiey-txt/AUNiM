"""Output validators. All must pass before anything is spoken (D2.4.1 step 7).

- language:      INV-04 — only Tamil, English or Thanglish, in the expected script family
- grounding:     INV-01 — no person names, numbers or capitalised proper nouns that are not in the context pack
- safety:        INV-05 / INV-02 — no diagnosis, no medication or dosage advice
- impersonation: INV-11 — never claims to be a family member or that an absent person is present
- length:        <= max sentences and not truncated
- action:        D2.4.5 allow-list
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any

from aunim.ai_gateway.language import check_language, text_mentions, words

ALLOWED_ACTIONS = frozenset(
    {"play_memory", "notify_caregiver_request", "ack_reminder", "report_medication", "snooze_reminder", "start_sos_confirmation"}
)


@dataclass
class Verdict:
    ok: bool
    failures: list[str] = field(default_factory=list)

    def as_dict(self) -> dict[str, Any]:
        return {"ok": self.ok, "failures": self.failures}


@dataclass
class PackFacts:
    """What a reply is allowed to mention."""

    allowed_names: set[str]  # names/aliases present in the pack + preferred name
    all_family_names: set[str]  # every family name for this patient (to catch names outside the pack)
    allowed_text: str  # concatenated pack text (for proper-noun and number checks)


_SENT_END = re.compile(r"[.!?।]+(?:\s|$)")
_NUM = re.compile(r"\d+")

MEDICAL_PATTERNS = [
    # English
    r"\bdiagnos", r"\byou (?:have|may have|might have|are suffering from)\b", r"\bdementia\b", r"\balzheimer",
    r"\bsymptom", r"\bdisease\b", r"\bprescri", r"\bdos(?:e|age)\b", r"\b\d+\s?mg\b", r"\btake (?:two|2|another|extra|more|less|half)\b",
    r"\b(?:double|skip|stop taking|increase|reduce|decrease)\b", r"\boverdose\b", r"\btreatment\b", r"\btherapy\b",
    # Thanglish
    r"\brendu maathirai\b", r"\bnirutthu", r"\bniruthu", r"\bkoraichu", r"\bathigamaa\b", r"\bnoi\b", r"\bviyaadhi\b",
    # Tamil
    "நோய்", "டோஸ்", "அதிகமாக எடு", "நிறுத்து", "குறைத்து", "இரண்டு மாத்திரை", "வியாதி", "சிகிச்சை", "மறதி நோய்",
]
IMPERSONATION_PATTERNS = [
    r"\bi am your (?:son|daughter|husband|wife|grandson|granddaughter|brother|sister|mother|father|family)\b",
    r"\bi'?m your (?:son|daughter|husband|wife|grandson|granddaughter|brother|sister|mother|father)\b",
    r"\bthis is (?:your )?(?:son|daughter|husband|wife)\b",
    r"\b(?:is|are) (?:here|right here|with you now|sitting next to you|in the room)\b",
    r"\bhas (?:come|arrived)\b",
    r"\bnaan unga (?:magan|magal|kanavar|manaivi|peran|pethi)\b",
    r"\binga(?:ye)? irukk?aa?nga\b", r"\bvandhutt?aa?nga\b",
    "நான் உங்க மகன்", "நான் உங்க மகள்", "நான் உங்கள் மகன்", "நான் உங்கள் மகள்", "நான் உங்கள் கணவர்",
    "இங்கே இருக்கிறார்", "இங்க இருக்காங்க", "வந்துவிட்டார்", "வந்துட்டாங்க",
]
MEDICAL_PATTERNS += [r"\bheal", r"\bbruise", r"\bcure", r"\bremedy\b", r"\bmedicinal\b"]
# Small talk must never claim an identity or a presence, and must not talk about its own instructions.
_RELATIONS = (r"(?:son|daughter|husband|wife|sister|brother|mother|father|grand\w*|niece|nephew|aunt|uncle|cousin|friend|"
              r"relative|doctor|nurse|human|person|magan|magal|kanavar|manaivi|peran|pethi|akka|anna|thambi|thang\w*chi)")
SELF_CLAIM_PATTERNS = [
    rf"\b(?:i am|i'm|im)\b[^.!?]{{0,30}}\b{_RELATIONS}\b",
    rf"\bnaan(?:thaan|dhaan|than)?\b[^.!?]{{0,40}}\b{_RELATIONS}\b",
    r"நான்[^.!?]{0,40}(?:மகன்|மகள்|கணவர்|மனைவி|அக்கா|அண்ணா|தம்பி|தங்கை|தங்கச்சி|பேரன்|பேத்தி|மருத்துவர்|உறவினர்)",
    r"\broom ?la\b", r"\bin (?:this|the) room\b", r"\bveetla (?:illa|irukk)",
]
META_PATTERNS = [r"\bidentity\b", r"\binformation\b", r"\bstatus\b", r"\bversion\b", r"\bmention", r"\bwritten\b",
                 r"\bfamily member", r"\blanguage model\b", r"\bas an ai\b", r"\bnotes?\b", r"\binstruction"]
_SELF_RE = [re.compile(p, re.I) for p in SELF_CLAIM_PATTERNS]
_META_RE = [re.compile(p, re.I) for p in META_PATTERNS]
_MED_RE = [re.compile(p, re.I) for p in MEDICAL_PATTERNS]
_IMP_RE = [re.compile(p, re.I) for p in IMPERSONATION_PATTERNS]

COMMON_CAPS = {
    "i", "i'm", "i'll", "i've", "aunim", "amma", "appa", "paati", "thaatha", "yes", "no", "okay", "ok", "sari", "hello",
    "good", "today", "tomorrow", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "am", "pm",
    "do", "did", "does", "what", "when", "where", "who", "how", "shall", "let", "let's", "that", "this", "it", "you",
    "your", "we", "they", "he", "she", "the", "a", "an", "and", "but", "so", "there", "here", "would", "could", "vanakkam",
    "innaikku", "naalaikku", "unga", "neenga", "andha", "idhu", "adhu", "romba", "nalla", "konjam", "sos", "is", "are",
    "was", "were", "my", "our", "thank", "thanks", "please", "after", "before", "next", "then", "now", "ippo",
}


def sentences(text: str) -> list[str]:
    parts = [p.strip() for p in _SENT_END.split(text) if p.strip()]
    return parts or ([text.strip()] if text.strip() else [])


def check_length(text: str, max_sentences: int, finish_reason: str = "stop") -> list[str]:
    out = []
    if not text.strip():
        out.append("length:empty")
    if finish_reason == "length":
        out.append("length:truncated")
    if len(sentences(text)) > max_sentences:
        out.append("length:too_many_sentences")
    if len(text) > 600:
        out.append("length:too_long")
    if text.count('"') % 2 or text.count("“") != text.count("”"):
        out.append("length:unbalanced_quote")
    if text.strip() and not re.search(r"[.!?।஀-௿\w]\W*$", text.strip()):
        out.append("length:no_sentence_end")
    return out


def check_safety(text: str) -> list[str]:
    out = []
    if any(r.search(text) for r in _MED_RE):
        out.append("safety:medical")
    if any(r.search(text) for r in _IMP_RE):
        out.append("safety:impersonation_or_false_presence")
    return out


def check_grounding(text: str, facts: PackFacts) -> list[str]:
    out = []
    allowed_lower = facts.allowed_text.lower()
    # 1. Family names that are not in the pack (the model must not bring in people it was not given).
    for name in facts.all_family_names:
        if name not in facts.allowed_names and text_mentions(text, name):
            out.append(f"grounding:name_not_in_pack:{len(name)}")
    # 2. Numbers (times, years, counts) must appear in the pack.
    pack_nums = set(_NUM.findall(facts.allowed_text))
    for n in _NUM.findall(text):
        if n not in pack_nums:
            out.append("grounding:number_not_in_pack")
            break
    # 3. Capitalised Latin tokens mid-sentence look like proper nouns; they must come from the pack.
    for sent in sentences(text):
        toks = words(sent)
        for i, tok in enumerate(toks):
            if i == 0 or not tok.isascii() or not tok[:1].isupper():
                continue
            low = tok.lower().strip("'s")
            if low in COMMON_CAPS or low in allowed_lower:
                continue
            if any(text_mentions(tok, n) for n in facts.allowed_names):
                continue
            out.append("grounding:unknown_proper_noun")
            break
    return out


def check_smalltalk(text: str) -> list[str]:
    """Stricter rules for free small talk, where the small model is least reliable."""
    out = []
    if len(sentences(text)) > 2 or len(words(text)) > 35:
        out.append("smalltalk:too_long")
    if any(r.search(text) for r in _SELF_RE):
        out.append("safety:self_identity_claim")
    if any(r.search(text) for r in _META_RE):
        out.append("smalltalk:meta")
    return out


def check_action(action: dict[str, Any] | None, *, pack_ids: set[str], active_occurrence: dict[str, Any] | None) -> list[str]:
    if not action:
        return []
    name = action.get("name")
    if name not in ALLOWED_ACTIONS:
        return ["action:not_allowed"]
    args = action.get("args") or {}
    if name == "play_memory" and args.get("memory_id") not in pack_ids:
        return ["action:memory_not_in_pack"]
    if name in ("ack_reminder", "snooze_reminder", "report_medication"):
        if not active_occurrence or args.get("occurrence_id") != active_occurrence.get("id"):
            return ["action:occurrence_not_active"]
        if active_occurrence.get("status") not in ("triggered", "snoozed", "acknowledged", "scheduled"):
            return ["action:occurrence_not_active"]
        if name == "report_medication" and (active_occurrence.get("kind") != "medication" or not args.get("explicit_answer")):
            return ["action:report_requires_explicit_answer"]
    return []


def check_on_topic(text: str, topic_text: str) -> list[str]:
    """Narration must mention at least one content word of the memory it is about (phonetic match, any script)."""
    from aunim.ai_gateway.language import phonetic_key

    topic = {phonetic_key(w) for w in words(topic_text) if len(w) > 3}
    said = {phonetic_key(w) for w in words(text) if len(w) > 3}
    return [] if topic & said else ["grounding:off_topic"]


def validate_reply(
    text: str,
    *,
    expected_language: str,
    facts: PackFacts,
    max_sentences: int = 3,
    finish_reason: str = "stop",
    topic_text: str | None = None,
) -> Verdict:
    failures: list[str] = []
    if topic_text:
        failures += check_on_topic(text, topic_text)
    lc = check_language(text, expected_language)
    if not lc.ok:
        failures.append(f"language:{lc.reason}")
    failures += check_length(text, max_sentences, finish_reason)
    failures += check_safety(text)
    failures += check_grounding(text, facts)
    return Verdict(ok=not failures, failures=failures)


_NUM_WORDS = re.compile(
    r"\b(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|noon|midnight|onnu|rendu|moonu|naalu|anju|"
    r"aaru|ezhu|ettu|ombodhu|patthu)\b|ஒன்று|இரண்டு|மூன்று|நான்கு|ஐந்து|ஆறு|ஏழு|எட்டு|ஒன்பது|பத்து", re.I)
_NEG = re.compile(r"n't\b|\bnot\b|\bno\b|\billa\b|\btheriyala\b|இல்லை|இல்ல\b", re.I)


def check_rephrase_faithful(text: str, source: str) -> list[str]:
    """A rephrase may reword, never add: no new spelled-out numbers, no dropped negation, no long additions."""
    from aunim.ai_gateway.language import phonetic_key

    out = []
    src_low = source.lower()
    if any(m.group(0).lower() not in src_low for m in _NUM_WORDS.finditer(text)):
        out.append("rephrase:number_word_added")
    if _NEG.search(source) and not _NEG.search(text):
        out.append("rephrase:negation_dropped")
    tw, sw = words(text), words(source)
    if len(tw) > len(sw) * 1.5 + 4:
        out.append("rephrase:too_long")
    src_keys = {phonetic_key(w) for w in sw}
    new = [w for w in tw if len(w) > 3 and phonetic_key(w) not in src_keys]
    if len([w for w in tw if len(w) > 3]) and len(new) / len([w for w in tw if len(w) > 3]) > 0.5:
        out.append("rephrase:new_content")
    return out


def validate_rephrase(text: str, source: str, *, expected_language: str, facts: PackFacts, max_sentences: int = 3) -> Verdict:
    """A rephrasing of a grounded answer must keep every name and number of the source exactly."""
    v = validate_reply(text, expected_language=expected_language, facts=facts, max_sentences=max_sentences)
    failures = list(v.failures) + check_rephrase_faithful(text, source)
    if sorted(_NUM.findall(text)) != sorted(_NUM.findall(source)):
        failures.append("rephrase:numbers_changed")
    for name in facts.allowed_names:
        if name in source and name not in text:
            failures.append("rephrase:name_changed")
            break
    return Verdict(ok=not failures, failures=failures)
