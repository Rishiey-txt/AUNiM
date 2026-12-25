"""IndicF5 TTS service (ai4bharat/IndicF5, MIT).

POST /synthesize {"text": "...", "voice": "female_ta"} -> audio/wav (24 kHz mono)
GET  /health -> {"ready": bool}

Voice prompts: IndicF5 clones the voice of a short reference clip. AUNiM ships only the Tamil reference prompt that
AI4Bharat publishes with IndicF5 (prompts/TAM_F_HAPPY_00001.wav). Adding a family member's recorded voice as a prompt
needs their explicit, recorded consent (spec A5, IndicF5 terms of use) and is not done here.

The model repository is gated on Hugging Face: accept its terms and run `hf auth login` once on this machine.
"""

from __future__ import annotations

import io
import os

os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")  # set before torch loads: ops MPS lacks fall back to the CPU
import threading
import time
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel, Field
from transformers import AutoModel

from f5_tts.infer.utils_infer import infer_process, preprocess_ref_audio_text  # noqa: E402  (installed with IndicF5)

MODEL_ID = os.environ.get("TTS_MODEL_ID", "ai4bharat/IndicF5")
# Diffusion steps: time grows linearly (~0.4 s/step on an M4 GPU). 16 keeps Tamil speech clear at half the default cost.
NFE_STEPS = int(os.environ.get("TTS_NFE_STEPS", "16"))
HERE = Path(__file__).resolve().parent
VOICES = {
    "female_ta": (HERE / "prompts" / "TAM_F_HAPPY_00001.wav",
                  "நான் நெனச்ச மாதிரியே அமேசான்ல பெரிய தள்ளுபடி வந்திருக்கு. கம்மி காசுக்கே அந்தப் புது சேம்சங் மாடல வாங்கிடலாம்."),
}

app = FastAPI(title="AUNiM TTS (IndicF5)")
_model = None
_error: str | None = None
_lock = threading.Lock()


def _device() -> str:
    if torch.cuda.is_available():
        return "cuda"
    return "mps" if torch.backends.mps.is_available() else "cpu"


def _load() -> None:
    """Load IndicF5 and keep its two networks (uncompiled) on the best local accelerator; the upstream wrapper only
    knows CUDA, so on a Mac it would otherwise run on the CPU at ~25 s per sentence."""
    global _model, _error
    try:
        m = AutoModel.from_pretrained(MODEL_ID, trust_remote_code=True)
        dev = _device()
        ema = getattr(m.ema_model, "_orig_mod", m.ema_model).to(dev).eval()
        voc = getattr(m.vocoder, "_orig_mod", m.vocoder).to(dev).eval()
        prompts = {k: preprocess_ref_audio_text(str(p), t) for k, (p, t) in VOICES.items()}
        _model = (ema, voc, dev, prompts)
    except Exception as exc:  # noqa: BLE001
        _error = f"{type(exc).__name__}: {exc}"[:500]


threading.Thread(target=_load, daemon=True).start()


class SynthIn(BaseModel):
    text: str = Field(min_length=1, max_length=600)
    voice: str = "female_ta"


@app.get("/health")
def health() -> dict[str, object]:
    return {"ready": _model is not None, "device": _model[2] if _model else None, "nfe_steps": NFE_STEPS, "model": MODEL_ID, "voices": sorted(VOICES), "error": _error}


@app.post("/synthesize")
def synthesize(body: SynthIn) -> Response:
    if _model is None:
        raise HTTPException(503, _error or "model loading")
    ema, voc, dev, prompts = _model
    ref_audio, ref_text = prompts.get(body.voice, prompts["female_ta"])
    t0 = time.perf_counter()
    with _lock, torch.inference_mode():
        audio, sr, _ = infer_process(ref_audio, ref_text, body.text, ema, voc, mel_spec_type="vocos", speed=1.0,
                                     device=dev, nfe_step=NFE_STEPS, show_info=lambda *_: None)
    audio = np.asarray(audio)
    if audio.dtype == np.int16:
        audio = audio.astype(np.float32) / 32768.0
    buf = io.BytesIO()
    sf.write(buf, audio.astype(np.float32), samplerate=sr, format="WAV")
    return Response(buf.getvalue(), media_type="audio/wav",
                    headers={"X-Latency-Ms": str(int((time.perf_counter() - t0) * 1000))})
