"""STT (IndicConformer) and TTS (IndicF5) adapters for the self-hosted model services in models/."""

from __future__ import annotations

import hashlib
import subprocess
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path

import httpx

from aunim.core.config import get_settings


class SpeechUnavailable(RuntimeError):
    pass


@dataclass
class STTResult:
    text: str
    language: str
    confidence: float | None
    latency_ms: int
    engine: str


class IndicConformerSTT:
    """Talks to models/stt_service (ai4bharat/indic-conformer-600m-multilingual, RNNT decoding)."""

    engine = "indicconformer"
    supported = {"ta"}

    def __init__(self, base_url: str | None = None) -> None:
        self.base_url = (base_url or get_settings().stt_base_url).rstrip("/")

    def healthy(self) -> bool:
        try:
            return httpx.get(f"{self.base_url}/health", timeout=2).json().get("ready") is True
        except (httpx.HTTPError, ValueError):
            return False

    def transcribe(self, audio: bytes, mime: str, language: str = "ta") -> STTResult:
        if language not in self.supported:
            raise SpeechUnavailable(f"IndicConformer does not transcribe '{language}'")
        t0 = time.perf_counter()
        try:
            r = httpx.post(f"{self.base_url}/transcribe", data={"language": language},
                           files={"audio": ("audio", audio, mime or "application/octet-stream")},
                           timeout=get_settings().model_timeout_seconds)
            r.raise_for_status()
        except httpx.HTTPError as exc:
            raise SpeechUnavailable(type(exc).__name__) from exc
        data = r.json()
        return STTResult(text=str(data.get("text", "")).strip(), language=language, confidence=data.get("confidence"),
                         latency_ms=int((time.perf_counter() - t0) * 1000), engine=self.engine)


class IndicF5TTS:
    """Talks to models/tts_service (ai4bharat/IndicF5). Output is cached on disk by content hash."""

    engine = "indicf5"

    def __init__(self, base_url: str | None = None) -> None:
        self.base_url = (base_url or get_settings().tts_base_url).rstrip("/")
        self.cache_dir = get_settings().media_dir.parent / "tts_cache"
        self.cache_dir.mkdir(parents=True, exist_ok=True)

    def healthy(self) -> bool:
        try:
            return httpx.get(f"{self.base_url}/health", timeout=2).json().get("ready") is True
        except (httpx.HTTPError, ValueError):
            return False

    @staticmethod
    def cache_key(text: str, voice: str, rate: str) -> str:
        return hashlib.sha256(f"indicf5|{voice}|{rate}|{text}".encode()).hexdigest()[:40]

    def path(self, key: str) -> Path:
        return self.cache_dir / f"{key}.m4a"

    def synthesize(self, text: str, voice: str = "female_ta", rate: str = "slow") -> str:
        """Return a cache key for audio of `text`; synthesises on a cache miss."""
        key = self.cache_key(text, voice, rate)
        out = self.path(key)
        if out.exists():
            return key
        try:
            r = httpx.post(f"{self.base_url}/synthesize", json={"text": text, "voice": voice},
                           timeout=get_settings().model_timeout_seconds)
            r.raise_for_status()
        except httpx.HTTPError as exc:
            raise SpeechUnavailable(type(exc).__name__) from exc
        tempo = "0.85" if rate == "slow" else "1.0"
        with tempfile.TemporaryDirectory() as tmp:
            wav = Path(tmp) / "in.wav"
            wav.write_bytes(r.content)
            res = subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", str(wav), "-af", f"atempo={tempo},loudnorm",
                                  "-ac", "1", "-c:a", "aac", "-b:a", "64k", str(out)], capture_output=True, timeout=120)
        if res.returncode != 0:
            raise SpeechUnavailable("transcode_failed")
        return key


_stt: IndicConformerSTT | None = None
_tts: IndicF5TTS | None = None


def get_stt() -> IndicConformerSTT:
    global _stt
    if _stt is None:
        _stt = IndicConformerSTT()
    return _stt


def get_tts() -> IndicF5TTS:
    global _tts
    if _tts is None:
        _tts = IndicF5TTS()
    return _tts
