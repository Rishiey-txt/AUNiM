"""Conversation endpoints (D5): sessions, turns (audio or text), cached TTS audio, orientation announcements."""

from __future__ import annotations

from aunim.languages import CONVERSATION_LANGUAGES

from typing import Any

from fastapi import BackgroundTasks, APIRouter, Depends, File, Form, Query, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from aunim.conversation import memory as conversation_memory
from aunim.activity.models import ConversationSession, ConversationTurn
from aunim.ai_gateway import fallbacks as fb
from aunim.ai_gateway import pipeline
from aunim.ai_gateway.adapters.llm import get_llm
from aunim.ai_gateway.adapters.speech import SpeechUnavailable, get_stt, get_tts
from aunim.core.authz import Actor, current_actor, current_device
from aunim.core.clock import utcnow
from aunim.core.db import get_db
from aunim.core.errors import AppError, Forbidden, NotFound
from aunim.core.logging import log
from aunim.core.security import verify_signed_path
from aunim.memories.models import Memory
from aunim.memories.service import serialize_memory
from aunim.patients.models import Patient

router = APIRouter(prefix="/v1/conversation", tags=["conversation"])
MAX_AUDIO = 8 * 1024 * 1024


@router.get("/status")
def ai_status(_: Actor = Depends(current_actor)) -> dict[str, Any]:
    return {"llm": get_llm().healthy(), "stt": get_stt().healthy(), "tts": get_tts().healthy(),
            "models": {"llm": "Sarvam 105B (conversations)", "stt": "Saaras v4", "tts": "Bulbul v4 Flash"}}


class SessionIn(BaseModel):
    mode: str = Field(default="free", pattern="^(free|reminiscence|limited)$")
    memory_id: str | None = None


def _patient(db: Session, actor: Actor) -> Patient:
    p = db.get(Patient, actor.patient_id)
    assert p
    return p


@router.post("/sessions", status_code=201)
def create_session(body: SessionIn, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    p = _patient(db, actor)
    opening = None
    if body.mode == "reminiscence":
        m = db.get(Memory, body.memory_id) if body.memory_id else None
        if m is None or m.patient_id != p.id or m.verification != "verified" or m.archived_at:
            raise NotFound("memory")
    s = ConversationSession(patient_id=p.id, device_id=actor.id, mode=body.mode, memory_id=body.memory_id)
    db.add(s)
    db.commit()
    pipeline.start_session(s.id, p.id, body.mode, body.memory_id)
    if body.mode == "reminiscence" and body.memory_id:
        m = db.get(Memory, body.memory_id)
        assert m
        composed = fb.memory_opening(serialize_memory(db, m), p.preferred_name or p.display_name)
        opening = _render(composed, p)
    return {"session_id": s.id, "mode": s.mode, "memory_id": s.memory_id, "opening": opening}


def _render(composed: fb.Composed, p: Patient, lang: str | None = None) -> dict[str, Any]:
    out_lang = lang or (p.reply_language if p.reply_language != "mirror" else "ta")
    out = pipeline.TurnOutput(intent="opening", intent_source="rule", input_language=out_lang, reply_language=out_lang,
                              text=composed.get(out_lang),
                              tts_text=composed.text["ta"] if out_lang == "ta-Latn" else composed.get(out_lang),
                              tts_language="ta" if out_lang == "ta-Latn" else out_lang, reply_source="composer",
                              cited=composed.cited, uncertainty=composed.uncertainty, action=None, validator_results={},
                              latency_ms={})
    pipeline.synthesize_segments(out, p)
    return {"language": out_lang, "text": out.text, "segments": out.segments, "cited_record_ids": out.cited}


@router.post("/sessions/{session_id}/end")
def end_session(session_id: str, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, str]:
    s = db.get(ConversationSession, session_id)
    if s is None or s.patient_id != actor.patient_id:
        raise NotFound("session")
    s.ended_at = s.ended_at or utcnow()
    db.commit()
    return {"status": "ended"}


def _run_turn(db: Session, actor: Actor, session_id: str, inp: pipeline.TurnInput, stt_meta: dict[str, Any], background: BackgroundTasks) -> dict[str, Any]:
    p = _patient(db, actor)
    s = db.get(ConversationSession, session_id)
    if s is None or s.patient_id != p.id:
        raise NotFound("session")
    pipe = pipeline.Pipeline(db, p, actor.id, s.id)
    epoch = conversation_memory.generation(db, p.id)
    out = pipe.run(inp)
    background.add_task(conversation_memory.summarize, p.id, s.id, pipe.state.turn_index, epoch, list(pipe.state.history), out.suggested_memory_id)
    out.latency_ms.update(stt_meta.get("latency", {}))
    pipeline.synthesize_segments(out, p)
    turn = ConversationTurn(session_id=s.id, patient_id=p.id, turn_index=pipe.state.turn_index, input_language=out.input_language,
                            intent=out.intent, reply_language=out.reply_language, reply_source=out.reply_source,
                            cited_record_ids=out.cited, validator_results=out.validator_results, latency_ms=out.latency_ms,
                            action=out.action)
    db.add(turn)
    s.last_turn_at = utcnow()
    db.commit()
    log("ai.turn", patient_id=p.id, intent=out.intent, reply_language=out.reply_language, result=out.reply_source,
        cited_count=len(out.cited), latency_ms=out.latency_ms.get("total"))
    return {
        "turn_id": turn.id, "session_id": s.id, "turn_index": turn.turn_index,
        "transcript": inp.text,  # echoed for on-screen captions only; not stored
        "stt": stt_meta.get("info"),
        "input_language": out.input_language, "intent": out.intent,
        "reply": {"language": out.reply_language, "text": out.text, "segments": out.segments},
        "reply_source": out.reply_source, "cited_record_ids": out.cited, "uncertainty": out.uncertainty,
        "action_request": out.action, "suggested_memory_id": out.suggested_memory_id,
        "next_reminder_stage": out.next_reminder_stage, "latency_ms": out.latency_ms,
    }


class TextTurn(BaseModel):
    session_id: str
    text: str = Field(max_length=1000)
    input_language: str | None = Field(default=None, pattern="^(bn|gu|hi|kn|ml|mr|od|pa|ta|te|en|ta-Latn)$")
    stt_engine: str | None = Field(default=None, max_length=32)  # e.g. "platform" when the device transcribed it
    active_occurrence_id: str | None = None
    reminder_stage: str | None = Field(default=None, pattern="^(ack|report)$")


@router.post("/turns")
def text_turn(body: TextTurn, background: BackgroundTasks, actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> dict[str, Any]:
    inp = pipeline.TurnInput(text=body.text, input_language=body.input_language,
                             active_occurrence_id=body.active_occurrence_id, reminder_stage=body.reminder_stage)
    return _run_turn(db, actor, body.session_id, inp, {"info": {"engine": body.stt_engine or "text"}}, background)


@router.post("/turns/audio")
async def audio_turn(
    background: BackgroundTasks,
    session_id: str = Form(...),
    audio: UploadFile = File(...),
    language: str = Form("ta"),
    active_occurrence_id: str | None = Form(None),
    reminder_stage: str | None = Form(None),
    actor: Actor = Depends(current_device),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    data = await audio.read()
    if len(data) > MAX_AUDIO:
        raise AppError("Recording too long", code="too_large")
    try:
        res = get_stt().transcribe(data, audio.content_type or "audio/webm", language)
    except SpeechUnavailable as exc:
        raise AppError("Speech recognition is not available right now", code="stt_unavailable", status_code=503) from exc
    inp = pipeline.TurnInput(text=res.text, input_language=language if language in CONVERSATION_LANGUAGES else None, stt_confidence=res.confidence,
                             active_occurrence_id=active_occurrence_id,
                             reminder_stage=reminder_stage if reminder_stage in ("ack", "report") else None)
    return _run_turn(db, actor, session_id, inp, {"latency": {"stt": res.latency_ms},
                                                   "info": {"engine": res.engine, "language": res.language}}, background)


@router.get("/orientation")
def orientation(lang: str | None = Query(default=None, pattern="^(bn|gu|hi|kn|ml|mr|od|pa|ta|te|en|ta-Latn)$"), actor: Actor = Depends(current_device),
                db: Session = Depends(get_db)) -> dict[str, Any]:
    p = _patient(db, actor)
    return _render(pipeline.orientation(db, p), p, lang)


@router.get("/tts/{key}")
def tts_audio(key: str, exp: int = Query(...), sig: str = Query(...)) -> FileResponse:
    if not verify_signed_path(f"/v1/conversation/tts/{key}", exp, sig):
        raise Forbidden("Link expired", code="bad_signature")
    if not key.isalnum():
        raise NotFound("audio")
    path = get_tts().path(key)
    if not path.exists():
        raise NotFound("audio")
    return FileResponse(path, media_type="audio/wav", headers={"Cache-Control": "private, max-age=86400"})


@router.get("/sessions")
def recent_sessions(actor: Actor = Depends(current_device), db: Session = Depends(get_db)) -> list[dict[str, Any]]:
    rows = db.scalars(select(ConversationSession).where(ConversationSession.patient_id == actor.patient_id)
                      .order_by(ConversationSession.started_at.desc()).limit(10))
    return [{"id": s.id, "mode": s.mode, "started_at": s.started_at.isoformat()} for s in rows]
