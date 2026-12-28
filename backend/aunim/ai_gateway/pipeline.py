"""Per-turn companion pipeline (D2.4.1).

audio -> STT (Sarvam Saaras) -> language ID -> intent (rules, then Sarvam's chat model) -> context pack -> reply
(grounded composer, optionally re-phrased by the LLM; LLM narration for reminiscence/small talk) -> validators ->
one constrained retry -> fallback -> TTS (Sarvam Bulbul for Tamil, device voice otherwise).

Facts about the patient's life are produced by the composer from records, so they are grounded by construction.
The LLM's free text is accepted only if every validator passes. AUNiM runs no self-hosted model: both STT/TTS
and the LLM are Sarvam API calls, so the companion is unavailable (falls back to curated replies and the
device's own voice) whenever Sarvam is unreachable or AUNIM_SARVAM_API_KEY is unset."""

from __future__ import annotations

from aunim.languages import CONVERSATION_LANGUAGES, LANGUAGES
from aunim.ai_gateway.adapters.speech import SpeechUnavailable

import re
import threading
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor, wait
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any
from zoneinfo import ZoneInfo

from sqlalchemy.orm import Session

from aunim.ai_gateway import context_packs as packs
from aunim.ai_gateway import fallbacks as fb
from aunim.ai_gateway import intents, prompts, tamil_speech
from aunim.ai_gateway.adapters.llm import LLMUnavailable, get_llm
from aunim.ai_gateway.adapters.speech import get_tts
from aunim.ai_gateway.language import detect_language, phonetic_key, script_of, words
from aunim.ai_gateway.validators import (
    Verdict,
    check_action,
    check_smalltalk,
    validate_rephrase,
    validate_reply,
)
from aunim.core.clock import utcnow
from aunim.core.config import get_settings
from aunim.core.ids import uuid7
from aunim.core.logging import log
from aunim.core.security import sign_path
from aunim.notifications import service as notifications
from aunim.patients.models import Patient

MAX_SENTENCES = 3
SESSION_TTL = timedelta(minutes=45)
PLAY_WORDS = ("play", "listen", "kelu", "kekkanum", "podu", "போடு", "கேட்க")


@dataclass
class SessionState:
    """Ephemeral, in-memory only (transcripts are not persisted by default, OD-12)."""

    patient_id: str
    mode: str = "free"
    memory_id: str | None = None
    pending: dict[str, Any] | None = None
    last_reply: dict[str, Any] | None = None
    answers: dict[str, dict[str, Any]] = field(default_factory=dict)
    history: list[tuple[str, str]] = field(default_factory=list)
    turn_index: int = 0
    expires_at: datetime = field(default_factory=lambda: utcnow() + SESSION_TTL)


_sessions: dict[str, SessionState] = {}
_lock = threading.Lock()


def get_session(session_id: str, patient_id: str) -> SessionState:
    with _lock:
        now = utcnow()
        for sid in [k for k, v in _sessions.items() if v.expires_at < now]:
            _sessions.pop(sid, None)
        st = _sessions.get(session_id)
        if st is None or st.patient_id != patient_id:
            st = SessionState(patient_id=patient_id)
            _sessions[session_id] = st
        st.expires_at = now + SESSION_TTL
        return st


def start_session(session_id: str, patient_id: str, mode: str, memory_id: str | None) -> SessionState:
    with _lock:
        st = SessionState(patient_id=patient_id, mode=mode, memory_id=memory_id)
        _sessions[session_id] = st
        return st


@dataclass
class TurnInput:
    text: str
    input_language: str | None = None
    stt_confidence: float | None = None
    active_occurrence_id: str | None = None
    reminder_stage: str | None = None  # ack | report


@dataclass
class TurnOutput:
    intent: str
    intent_source: str
    input_language: str
    reply_language: str
    text: str
    tts_text: str
    tts_language: str
    reply_source: str  # composer | llm | llm_rephrase | fallback
    cited: list[str]
    uncertainty: str
    action: dict[str, Any] | None
    validator_results: dict[str, Any]
    latency_ms: dict[str, int]
    suggested_memory_id: str | None = None
    next_reminder_stage: str | None = None
    segments: list[dict[str, Any]] = field(default_factory=list)


def reply_language_for(patient: Patient, input_language: str) -> str:
    return input_language if patient.reply_language == "mirror" else patient.reply_language


def _norm(text: str) -> str:
    return " ".join(phonetic_key(w) for w in words(text))


def _llm_ok() -> bool:
    try:
        return bool(get_llm().healthy())
    except Exception:  # noqa: BLE001
        return False


def _llm_text(messages: list[dict[str, Any]], max_tokens: int = 140) -> tuple[str, str]:
    res = get_llm().chat(messages, max_tokens=max_tokens, temperature=0.3, stop=["\n\n", "PATIENT:", "NOTES:"])
    text = res.text.strip().strip('"').strip()
    text = re.sub(r"^(AUNiM|Assistant)\s*:\s*", "", text, flags=re.I)
    return text, res.finish_reason


class Pipeline:
    def __init__(self, db: Session, patient: Patient, device_id: str | None, session_id: str) -> None:
        self.db = db
        self.patient = patient
        self.device_id = device_id
        self.session_id = session_id
        self.state = get_session(session_id, patient.id)
        self.tz = ZoneInfo(patient.timezone)
        self.name = patient.preferred_name or patient.display_name
        self.lat: dict[str, int] = {}
        self.validator_log: dict[str, Any] = {}

    def _now_local(self) -> datetime:
        return utcnow().astimezone(self.tz)

    # --- main entry -------------------------------------------------------------------------------------------

    def run(self, inp: TurnInput) -> TurnOutput:
        t0 = time.perf_counter()
        text = inp.text.strip()
        in_lang = inp.input_language if inp.input_language in CONVERSATION_LANGUAGES else detect_language(text)
        out_lang = reply_language_for(self.patient, in_lang)
        self.state.turn_index += 1

        if not text or len(text) < 2 or (inp.stt_confidence is not None and inp.stt_confidence < 0.35):
            return self._finish(inp, "smalltalk", "rule", in_lang, out_lang, fb.LOW_STT, "fallback", t0)

        family = packs.verified_family(self.db, self.patient.id)
        mentioned = packs.mentioned_family(family, text)
        all_names = {n for f in family for n in [f.name, *(f.aliases or [])]}

        # Pending confirmation from the previous turn (notify caregiver / SOS).
        if self.state.pending:
            handled = self._resolve_pending(text, inp, in_lang, out_lang, t0)
            if handled:
                return handled

        memory_hits = 0
        if self.state.mode == "reminiscence" and self.state.memory_id:
            memory_hits = 1
        has_reminder = bool(inp.active_occurrence_id)
        ti = time.perf_counter()
        res = intents.classify_rules(text, has_active_reminder=has_reminder, family_mentioned=bool(mentioned),
                                     memory_hits=0)
        if res is None and any(cue in text.lower() for cue in ("continue", "yesterday", "நேற்று", "தொடர்", "nethu", "netru", "thodaru")):
            res = intents.IntentResult("memory_request", "rule", "continuation")
        if res is None and self.state.mode == "reminiscence":
            res = intents.IntentResult("memory_request", "rule", "reminiscence")
        if res is None:
            from aunim.memories.service import retrieve

            memory_hits = len(retrieve(self.db, self.patient.id, text, limit=1))
            if memory_hits:
                res = intents.IntentResult("memory_request", "rule", "retrieval")
        if res is None and (topic := intents.smalltalk_topic(text)):
            res = intents.IntentResult("smalltalk", "rule", f"topic:{topic}")
        if res is None:
            res = self._llm_intent(text, family_mentioned=bool(mentioned))
        self.lat["intent"] = int((time.perf_counter() - ti) * 1000)

        intent, detail = res.intent, res.detail
        # Read caregiver records again on every turn so an edited or elapsed plan takes effect.
        handler = getattr(self, f"_h_{intent}", self._h_smalltalk)
        out = handler(text=text, detail=detail, inp=inp, in_lang=in_lang, out_lang=out_lang, mentioned=mentioned,
                      all_names=all_names, t0=t0, intent_source=res.source)
        return out

    # --- helpers ----------------------------------------------------------------------------------------------

    def _llm_intent(self, text: str, *, family_mentioned: bool) -> intents.IntentResult:
        if not _llm_ok():
            return intents.IntentResult("smalltalk", "default")
        try:
            res = get_llm().chat(intents.llm_messages(text), max_tokens=20, temperature=0.0, json_schema=intents.LLM_SCHEMA)
            parsed = intents.parse_llm(res.text)
        except LLMUnavailable:
            parsed = None
        # Rule-only intents can never come from the LLM; facts intents from the LLM still go through packs.
        if parsed:
            parsed = intents.accept_llm_intent(parsed, text, family_mentioned=family_mentioned)
        return intents.IntentResult(parsed, "llm") if parsed else intents.IntentResult("smalltalk", "default")

    def _finish(self, inp: TurnInput, intent: str, intent_source: str, in_lang: str, out_lang: str, composed: fb.Composed,
                source: str, t0: float, *, text: str | None = None, action: dict[str, Any] | None = None,
                suggested_memory_id: str | None = None, next_stage: str | None = None,
                active: dict[str, Any] | None = None, pack_ids: set[str] | None = None) -> TurnOutput:
        reply = text if text is not None else composed.get(out_lang)
        if out_lang not in composed.text and text is None:
            # Translate the grounded composer output. If translation fails, identify
            # the actual language so the client can speak the fallback correctly.
            import httpx
            from aunim.system import runtime
            settings = get_settings()
            try:
                response = httpx.post(
                    f"{settings.sarvam_base_url.rstrip('/')}/translate",
                    headers={"api-subscription-key": runtime.effective(settings.sarvam_api_key)},
                    json={"input": reply, "source_language_code": "en-IN",
                          "target_language_code": LANGUAGES[out_lang][1], "model": "mayura:v1"},
                    timeout=settings.sarvam_timeout_seconds,
                )
                response.raise_for_status()
                translated = response.json()["translated_text"]
                if not isinstance(translated, str) or not translated.strip():
                    raise ValueError("empty translation")
                reply = translated
            except (httpx.HTTPError, ValueError, KeyError):
                out_lang = "en"
        # Stored stories can contain Tamil script even when the selected reply
        # language is Thanglish. Keep the visible reply in Latin script.
        if out_lang == "ta-Latn":
            from aunim.ai_gateway.language import tamil_to_latin
            reply = tamil_to_latin(reply)
        # TTS text: Thanglish composer replies are spoken from their Tamil-script twin by the Tamil voice (D2.4.3).
        # A re-phrasing carries the same facts as its source, so the Tamil twin still says what is on screen.
        if (text is None or source == "llm_rephrase") and out_lang == "ta-Latn" and composed.text.get("ta"):
            tts_text, tts_lang = composed.text["ta"], "ta"
        else:
            tts_text, tts_lang = reply, out_lang
        if action:
            failures = check_action(action, pack_ids=pack_ids or set(), active_occurrence=active)
            self.validator_log["action"] = failures
            if failures:
                log("ai.action_blocked", intent=intent, result=",".join(failures))
                action = None
        self.lat["total"] = int((time.perf_counter() - t0) * 1000)
        out = TurnOutput(intent=intent, intent_source=intent_source, input_language=in_lang, reply_language=out_lang,
                         text=reply, tts_text=tts_text, tts_language=tts_lang, reply_source=source, cited=composed.cited,
                         uncertainty=composed.uncertainty, action=action, validator_results=self.validator_log,
                         latency_ms=self.lat, suggested_memory_id=suggested_memory_id, next_reminder_stage=next_stage)
        self.state.last_reply = {"composed": composed, "text": reply, "lang": out_lang, "source": source}
        if inp.text:
            self.state.history.append((inp.text, reply))
            self.state.history = self.state.history[-6:]
        return out

    def _try_llm(self, kind: str, messages: list[dict[str, Any]], out_lang: str, facts: Any, source_text: str | None = None,
                 max_tokens: int = 140, topic_text: str | None = None,
                 extra_check: Callable[[str], list[str]] | None = None) -> str | None:
        """Run the LLM with validators; one constrained retry; None means use the composer/fallback."""
        if not _llm_ok():
            self.validator_log[kind] = {"ok": False, "failures": ["llm_unavailable"]}
            return None
        tl = time.perf_counter()
        msgs = list(messages)
        for attempt in range(2):
            try:
                text, finish = _llm_text(msgs, max_tokens)
            except LLMUnavailable:
                self.validator_log[kind] = {"ok": False, "failures": ["llm_unavailable"]}
                return None
            v = (validate_rephrase(text, source_text, expected_language=out_lang, facts=facts, max_sentences=MAX_SENTENCES)
                 if source_text is not None else
                 validate_reply(text, expected_language=out_lang, facts=facts, max_sentences=MAX_SENTENCES, finish_reason=finish,
                                 topic_text=topic_text))
            if extra_check and (more := extra_check(text)):
                v = Verdict(ok=False, failures=v.failures + more)
            self.validator_log[f"{kind}_{attempt}"] = v.as_dict()
            if v.ok:
                self.lat[kind] = int((time.perf_counter() - tl) * 1000)
                return text
            problems = ", ".join(sorted({f.split(":")[0] for f in v.failures}))
            msgs = msgs + [{"role": "assistant", "content": text},
                           {"role": "user", "content": f"That reply broke the rules ({problems}). Try again: shorter, "
                                                       f"only the given facts, in {prompts.LANG_NAME[out_lang]}."}]
        self.lat[kind] = int((time.perf_counter() - tl) * 1000)
        return None

    def _rephrase(self, composed: fb.Composed, out_lang: str, pack: packs.ContextPack, all_names: set[str]) -> tuple[str | None, str]:
        if not get_settings().llm_rephrase_facts:
            return None, "composer"
        src = composed.get(out_lang)
        if out_lang not in composed.text:
            return None, "composer"
        facts = pack.facts(all_names)
        facts.allowed_text += " " + src
        text = self._try_llm("rephrase", prompts.rephrase_messages(out_lang, src), out_lang, facts, source_text=src, max_tokens=90)
        return (text, "llm_rephrase") if text else (None, "composer")

    # --- intent handlers ----------------------------------------------------------------------------------------

    def _h_sos(self, *, inp: TurnInput, in_lang: str, out_lang: str, t0: float, intent_source: str, **_: Any) -> TurnOutput:
        return self._finish(inp, "sos", intent_source, in_lang, out_lang, fb.SOS_CONFIRM, "composer", t0,
                            action={"name": "start_sos_confirmation", "args": {}})

    def _h_repeat(self, *, inp: TurnInput, in_lang: str, out_lang: str, t0: float, intent_source: str, **_: Any) -> TurnOutput:
        last = self.state.last_reply
        if not last:
            return self._finish(inp, "repeat", intent_source, in_lang, out_lang, fb.FALLBACK, "fallback", t0)
        composed: fb.Composed = last["composed"]
        text = last["text"] if last["lang"] == out_lang else None
        source = last["source"] if text is not None and last["source"] == "llm_rephrase" else "composer"
        return self._finish(inp, "repeat", intent_source, in_lang, out_lang, composed, source, t0, text=text)

    def _h_reminder_response(self, *, detail: str | None, inp: TurnInput, in_lang: str, out_lang: str, t0: float,
                             intent_source: str, **_: Any) -> TurnOutput:
        pack, occ = packs.pack_reminder(self.db, self.patient, inp.active_occurrence_id)
        if occ is None:
            return self._finish(inp, "reminder_response", intent_source, in_lang, out_lang, fb.FALLBACK, "fallback", t0)
        oid = occ["id"]
        is_med = occ["kind"] == "medication"
        stage = inp.reminder_stage or "ack"
        action: dict[str, Any] | None
        next_stage = None
        if detail == "later":
            composed, action = fb.REMINDER_SNOOZE, {"name": "snooze_reminder", "args": {"occurrence_id": oid, "minutes": occ.get("snooze_min", 10)}}
        elif stage == "report" and is_med and detail in ("yes", "no"):
            composed = fb.REPORT_TAKEN if detail == "yes" else fb.REPORT_NOT_TAKEN
            action = {"name": "report_medication", "args": {"occurrence_id": oid, "taken": detail == "yes", "explicit_answer": True}}
        elif detail == "unsure" or (stage == "report" and detail not in ("yes", "no")):
            composed, action = fb.NO_PROBLEM, None  # "Not sure" keeps `acknowledged` only (T2.6 #3)
        elif detail == "no":
            composed, action = fb.REMINDER_SNOOZE, {"name": "snooze_reminder", "args": {"occurrence_id": oid, "minutes": occ.get("snooze_min", 10)}}
        else:
            action = {"name": "ack_reminder", "args": {"occurrence_id": oid}}
            if is_med:
                composed, next_stage = fb.ASK_TAKEN, "report"
            else:
                composed = fb.REMINDER_ACK
        composed = fb.Composed(composed.text, [oid], composed.uncertainty)
        return self._finish(inp, "reminder_response", intent_source, in_lang, out_lang, composed, "composer", t0,
                            action=action, next_stage=next_stage, active=occ, pack_ids=pack.ids)

    def _h_help_request(self, *, detail: str | None, inp: TurnInput, in_lang: str, out_lang: str, t0: float,
                        intent_source: str, **_: Any) -> TurnOutput:
        reason = detail or "other"
        self.state.pending = {"type": "notify", "reason": reason}
        return self._finish(inp, "help_request", intent_source, in_lang, out_lang, fb.HELP_REASONS[reason], "composer", t0)

    def _resolve_pending(self, text: str, inp: TurnInput, in_lang: str, out_lang: str, t0: float) -> TurnOutput | None:
        pending = self.state.pending or {}
        if intents._has(text, intents.YES):
            self.state.pending = None
            if pending.get("type") == "notify":
                res = notifications.caregiver_request(self.db, patient_id=self.patient.id, patient_name=self.name,
                                                      device_id=self.device_id, event_id=uuid7(),
                                                      reason_code=pending.get("reason", "other"))
                self.db.commit()
                composed = fb.HELP_SENT if res["status"] == "sent" else fb.HELP_LIMIT
                return self._finish(inp, "help_request", "rule", in_lang, out_lang, composed, "composer", t0,
                                    action={"name": "notify_caregiver_request", "args": {"reason_code": pending.get("reason"),
                                                                                         "status": res["status"]}})
        if intents._has(text, intents.NO):
            self.state.pending = None
            return self._finish(inp, "help_request", "rule", in_lang, out_lang, fb.NO_PROBLEM, "composer", t0)
        self.state.pending = None
        return None

    def _h_out_of_scope(self, *, detail: str | None, inp: TurnInput, in_lang: str, out_lang: str, t0: float,
                        intent_source: str, **_: Any) -> TurnOutput:
        if detail == "medical":
            return self._finish(inp, "out_of_scope", intent_source, in_lang, out_lang, fb.MEDICAL, "composer", t0)
        composed = fb.tri("I'm not sure about that. Shall we look at your photos or today's plan?",
                          "Adhu enakku theriyala. Unga photos illa innaikku plan paarkalaamaa?",
                          "அது எனக்குத் தெரியவில்லை. உங்கள் புகைப்படங்களை அல்லது இன்றைய திட்டத்தைப் பார்க்கலாமா?",
                          uncertainty="missing_record")
        return self._finish(inp, "out_of_scope", intent_source, in_lang, out_lang, composed, "composer", t0)

    def _h_schedule_question(self, *, detail: str | None, inp: TurnInput, in_lang: str, out_lang: str, all_names: set[str],
                             t0: float, intent_source: str, **_: Any) -> TurnOutput:
        now_local = self._now_local()
        if detail == "date":
            return self._finish(inp, "schedule_question", intent_source, in_lang, out_lang, fb.date_answer(now_local), "composer", t0)
        if detail == "time":
            return self._finish(inp, "schedule_question", intent_source, in_lang, out_lang, fb.time_answer(now_local), "composer", t0)
        tp = time.perf_counter()
        pack = packs.pack_schedule(self.db, self.patient)
        self.lat["context"] = int((time.perf_counter() - tp) * 1000)
        composed = fb.schedule_answer(pack.items, now_local)
        text, source = self._rephrase(composed, out_lang, pack, all_names)
        return self._finish(inp, "schedule_question", intent_source, in_lang, out_lang, composed, source, t0, text=text)

    def _h_medication_question(self, *, inp: TurnInput, in_lang: str, out_lang: str, t0: float, intent_source: str, **_: Any) -> TurnOutput:
        pack = packs.pack_medication(self.db, self.patient)
        # Never re-phrased: medication names, dosage and instructions are spoken verbatim (INV-02, B5.5).
        composed = fb.medication_answer(pack.items, self._now_local())
        return self._finish(inp, "medication_question", intent_source, in_lang, out_lang, composed, "composer", t0)

    def _h_meal_question(self, *, inp: TurnInput, in_lang: str, out_lang: str, t0: float, intent_source: str, **_: Any) -> TurnOutput:
        pack = packs.pack_meals(self.db, self.patient)
        return self._finish(inp, "meal_question", intent_source, in_lang, out_lang, fb.meal_answer(pack.items), "composer", t0)

    def _h_person_question(self, *, text: str, inp: TurnInput, in_lang: str, out_lang: str, mentioned: list[Any],
                           all_names: set[str], t0: float, intent_source: str, **_: Any) -> TurnOutput:
        members = mentioned
        if not members:
            family = packs.verified_family(self.db, self.patient.id)
            rel_hits = []
            low = text.lower()
            for f in family:
                r_en, r_tl, r_ta = fb.rel(f.relationship)
                if any(re.search(rf"\b{re.escape(x.lower())}\b", low) if x.isascii() else x in text for x in {r_en, r_tl, r_ta}):
                    rel_hits.append(f)
            members = rel_hits
        if not members:
            return self._finish(inp, "person_question", intent_source, in_lang, out_lang, fb.unknown_person(), "composer", t0)
        pack = packs.pack_person(self.db, self.patient, members)
        item = pack.items[0]
        composed = fb.person_answer(item["member"], item["events"], self._now_local())
        if len(members) > 1 and not mentioned:
            names = " / ".join(m.name for m in members[:3])
            composed = fb.tri(f"{names}: {composed.get('en')}", f"{names}: {composed.get('ta-Latn')}", f"{names}: {composed.get('ta')}",
                              composed.cited, "ambiguous_person")
        text_out, source = self._rephrase(composed, out_lang, pack, all_names)
        return self._finish(inp, "person_question", intent_source, in_lang, out_lang, composed, source, t0, text=text_out)

    def _h_memory_request(self, *, text: str, inp: TurnInput, in_lang: str, out_lang: str, all_names: set[str], t0: float,
                          intent_source: str, **_: Any) -> TurnOutput:
        tp = time.perf_counter()
        from aunim.conversation.memory import recalled_memory, recalled_topic
        fixed = self.state.memory_id if self.state.mode == "reminiscence" else None
        if not fixed and any(cue in text.lower() for cue in ("yesterday", "continue", "நேற்று", "தொடர்", "nethu", "netru", "thodaru")):
            fixed = recalled_memory(self.db, self.patient.id, self.session_id)
            if not fixed:
                topic = recalled_topic(self.db, self.patient.id, self.session_id)
                if topic:
                    return self._h_smalltalk(text=text, detail=f"topic:{topic}", inp=inp,
                                            in_lang=in_lang, out_lang=out_lang, all_names=all_names,
                                            t0=t0, intent_source=intent_source)
                return self._finish(inp, "memory_request", intent_source, in_lang, out_lang,
                                    fb.no_memory(), "composer", t0)
        pack = packs.pack_memory(self.db, self.patient, text, fixed)
        self.lat["context"] = int((time.perf_counter() - tp) * 1000)
        if not pack.items:
            if self.state.mode != "reminiscence" and not intents.is_explicit_memory(text):
                topic = intents.smalltalk_topic(text)
                return self._h_smalltalk(text=text, detail=f"topic:{topic}" if topic else None, inp=inp, in_lang=in_lang, out_lang=out_lang,
                                         all_names=all_names, t0=t0, intent_source=intent_source)
            return self._finish(inp, "memory_request", intent_source, in_lang, out_lang, fb.no_memory(), "composer", t0)
        mem = pack.items[0]
        rec = next(r for r in pack.records if r["id"] == mem["id"])
        composed = fb.memory_answer(mem)
        action = None
        if mem.get("narration_media_id") and any(w in text.lower() for w in PLAY_WORDS):
            action = {"name": "play_memory", "args": {"memory_id": mem["id"]}}
        facts = pack.facts(all_names)
        facts.allowed_names.add(self.name)
        facts.allowed_text += f" {self.name}"
        topic = " ".join(str(v) for k, v in rec["fields"].items() if v and k in ("title", "story", "place", "photo_description"))
        llm_text = self._try_llm("narrate", prompts.narrate_messages(out_lang, rec["fields"], text, self.state.history), out_lang,
                                 facts, topic_text=topic)
        return self._finish(inp, "memory_request", intent_source, in_lang, out_lang, composed, "llm" if llm_text else "composer",
                            t0, text=llm_text, action=action, suggested_memory_id=mem["id"], pack_ids=pack.ids)

    def _h_smalltalk(self, *, text: str, detail: str | None, inp: TurnInput, in_lang: str, out_lang: str, all_names: set[str],
                     t0: float, intent_source: str, **_: Any) -> TurnOutput:
        if detail == "identity":
            return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, fb.NOT_PRESENT, "composer", t0)
        if detail == "thanks":
            return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, fb.thanks_reply(), "composer", t0)
        if detail == "topic:uncertain":
            return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, fb.TOPIC_REPLIES["uncertain"], "composer", t0)
        if detail and detail.startswith("topic:") and detail[6:] in fb.TOPIC_REPLIES and detail[6:] not in ("distress", "uncertain"):
            return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, fb.TOPIC_REPLIES[detail[6:]], "composer", t0)
        composed = fb.TOPIC_REPLIES[detail[6:]] if detail in ("topic:distress", "topic:uncertain") else fb.greeting(self.name)
        if detail == "greeting":
            return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, composed, "composer", t0)
        pack = packs.pack_smalltalk(self.db, self.patient)
        llm_text = self._try_llm("smalltalk", prompts.smalltalk_messages(out_lang, self.name, text, self.state.history),
                                 out_lang, pack.facts(all_names), max_tokens=80, extra_check=check_smalltalk)
        if llm_text is None and detail not in ("topic:distress", "topic:uncertain"):
            composed = fb.tri("I'm here with you. Would you like to look at your photos or hear today's plan?",
                              "Naan unga kooda irukken. Photos paarkalaamaa, illa innaikku plan kekkalaamaa?",
                              "நான் உங்களுடன் இருக்கிறேன். புகைப்படங்களைப் பார்க்கலாமா, அல்லது இன்றைய திட்டத்தைக் கேட்கலாமா?")
        return self._finish(inp, "smalltalk", intent_source, in_lang, out_lang, composed, "llm" if llm_text else "fallback", t0,
                            text=llm_text)


# --- TTS ---------------------------------------------------------------------------------------------------------


_tts_pool = ThreadPoolExecutor(max_workers=2, thread_name_prefix="sarvamtts")


def synthesize_segments(out: TurnOutput, patient: Patient) -> list[dict[str, Any]]:
    """Sarvam's Bulbul voice for Tamil script; platform voice for English and for Latin-script Thanglish (OD-03/OD-04).

    A Tamil reply is split by script: Tamil runs (numbers spelled out) go to Bulbul, Latin runs such as medicine names
    are read verbatim by the device's English voice. If Bulbul cannot finish within the budget, the whole reply is
    spoken by the device's Tamil voice right away while synthesis completes in the background to warm the cache."""
    ts = time.perf_counter()
    device_ta = [{"lang": "ta", "text": out.text, "device_tts": {"locale": "ta-IN", "text": out.tts_text}}]
    if out.tts_language in LANGUAGES and out.tts_language not in ("ta", "en"):
        language = LANGUAGES[out.tts_language][1]
        try:
            key = get_tts().synthesize(out.tts_text, rate=patient.speech_rate, language=language)
            segs = [{"lang": out.tts_language, "text": out.text, "audio_url": sign_path(f"/v1/conversation/tts/{key}", 3600), "engine": "bulbul:v4-flash"}]
        except SpeechUnavailable:
            segs = [{"lang": out.tts_language, "text": out.text, "device_tts": {"locale": language, "text": out.tts_text}}]
    elif out.tts_language == "ta" and script_of(out.tts_text) in ("Taml", "Mixed"):
        tts = get_tts()
        voice = patient.voice or "female_ta"
        runs = tamil_speech.split_runs(out.tts_text)
        jobs = {i: _tts_pool.submit(tts.synthesize, tamil_speech.spell_numbers(t), voice=voice, rate=patient.speech_rate)
                for i, (kind, t) in enumerate(runs) if kind == "ta"}
        done, pending = wait(jobs.values(), timeout=get_settings().tts_budget_seconds)
        if pending or any(f.exception() for f in done):
            segs = device_ta
            out.latency_ms["tts_fallback"] = 1
        else:
            segs = []
            for i, (kind, t) in enumerate(runs):
                if kind == "ta":
                    key = jobs[i].result()
                    segs.append({"lang": "ta", "text": t, "audio_url": sign_path(f"/v1/conversation/tts/{key}", 3600),
                                 "engine": "bulbul:v4-flash"})
                else:
                    segs.append({"lang": "en", "text": t, "device_tts": {"locale": "en-IN", "text": t}})
    else:
        # English and Latin-script Thanglish also need an audible reply on devices
        # without an installed system TTS voice. Prefer Bulbul when available.
        segs = [{"lang": out.reply_language, "text": out.text,
                 "device_tts": {"locale": "en-IN", "text": out.tts_text}}]
        tts = get_tts()
        if tts.healthy():
            job = _tts_pool.submit(tts.synthesize, out.tts_text, rate=patient.speech_rate, language="en-IN")
            done, _ = wait([job], timeout=min(5.0, get_settings().tts_budget_seconds))
            if done and job.exception() is None:
                segs = [{"lang": out.reply_language, "text": out.text,
                         "audio_url": sign_path(f"/v1/conversation/tts/{job.result()}", 3600),
                         "engine": "bulbul:v4-flash"}]
            else:
                out.latency_ms["tts_fallback"] = 1
    out.latency_ms["tts"] = int((time.perf_counter() - ts) * 1000)
    out.segments = segs
    return segs


def orientation(db: Session, patient: Patient) -> fb.Composed:
    now_local = utcnow().astimezone(ZoneInfo(patient.timezone))
    items = packs.upcoming_occurrences(db, patient, None, 1, 1)
    nxt = items[0] if items and items[0]["local"].date() == now_local.date() else None
    return fb.orientation(now_local, patient.preferred_name or patient.display_name, nxt)
