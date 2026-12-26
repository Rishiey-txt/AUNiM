"""STT (Sarvam Saaras) and TTS (Sarvam Bulbul) adapters. AUNiM is API-only: no self-hosted speech models."""

from __future__ import annotations

import base64
import hashlib
import time
from dataclasses import dataclass
from pathlib import Path

import httpx

from aunim.core.config import get_settings
from aunim.system import runtime
from aunim.languages import LANGUAGES


class SpeechUnavailable(RuntimeError):
    pass


@dataclass
class STTResult:
    text: str
    language: str
    confidence: float | None
    latency_ms: int
    engine: str


class SarvamSTT:
    engine = "saaras:v4"

    def healthy(self) -> bool:
        return bool(runtime.effective(get_settings().sarvam_api_key))

    def transcribe(self, audio: bytes, mime: str, language: str = "ta") -> STTResult:
        settings = get_settings()
        start = time.perf_counter()
        try:
            response = httpx.post(
                f"{settings.sarvam_base_url.rstrip('/')}/speech-to-text",
                headers={"api-subscription-key": runtime.effective(settings.sarvam_api_key)},
                data={"model": self.engine, "mode": "codemix"},
                files={"file": ("speech.m4a", audio, mime or "audio/mp4")},
                timeout=settings.sarvam_timeout_seconds,
            )
            response.raise_for_status()
            result = response.json()
            return STTResult(str(result["transcript"]).strip(), language, None,
                             int((time.perf_counter() - start) * 1000), self.engine)
        except (httpx.HTTPError, ValueError, KeyError) as exc:
            raise SpeechUnavailable("sarvam_stt_unavailable") from exc


class SarvamTTS:
    engine = "bulbul:v4-flash"

    def __init__(self) -> None:
        self.cache_dir = get_settings().media_dir.parent / "tts_cache"
        self.cache_dir.mkdir(parents=True, exist_ok=True)

    def healthy(self) -> bool:
        return bool(runtime.effective(get_settings().sarvam_api_key))

    @staticmethod
    def cache_key(text: str, voice: str, rate: str, language: str = "ta-IN") -> str:
        return hashlib.sha256(f"bulbul:v4-flash|{language}|{voice}|{rate}|{text}".encode()).hexdigest()[:40]

    def path(self, key: str) -> Path:
        return self.cache_dir / f"{key}.wav"

    def synthesize(self, text: str, voice: str = "female_ta", rate: str = "slow", language: str = "ta-IN") -> str:
        """Return a cache key for audio of `text`; synthesises on a cache miss."""
        settings = get_settings()
        key = self.cache_key(text, voice, rate, language)
        output = self.path(key)
        if output.exists():
            return key
        try:
            response = httpx.post(
                f"{settings.sarvam_base_url.rstrip('/')}/text-to-speech",
                headers={"api-subscription-key": runtime.effective(settings.sarvam_api_key)},
                json={"text": text, "language_code": language, "model": self.engine,
                      "speaker": "simran_en_customer", "pace": 0.85 if rate == "slow" else 1.0,
                      "output_audio_codec": "wav"},
                timeout=settings.sarvam_timeout_seconds,
            )
            response.raise_for_status()
            output.write_bytes(base64.b64decode(response.json()["audios"][0]))
            return key
        except (httpx.HTTPError, ValueError, KeyError, IndexError) as exc:
            raise SpeechUnavailable("sarvam_tts_unavailable") from exc


_stt: SarvamSTT | None = None
_tts: SarvamTTS | None = None


def get_stt() -> SarvamSTT:
    global _stt
    if _stt is None:
        _stt = SarvamSTT()
    return _stt


def get_tts() -> SarvamTTS:
    global _tts
    if _tts is None:
        _tts = SarvamTTS()
    return _tts
