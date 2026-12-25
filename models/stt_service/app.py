"""IndicConformer STT service (ai4bharat/indic-conformer-600m-multilingual, MIT).

POST /transcribe  multipart: audio=<file>, language=ta  ->  {"text": "...", "language": "ta", "confidence": null}
GET  /health      -> {"ready": bool}

The model repository is gated on Hugging Face: accept its terms and run `hf auth login` once on this machine.
Runs locally; audio never leaves the machine and is not stored.
"""

from __future__ import annotations

import os
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import torch
import torchaudio
from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from transformers import AutoModel

MODEL_ID = os.environ.get("STT_MODEL_ID", "ai4bharat/indic-conformer-600m-multilingual")
DECODER = os.environ.get("STT_DECODER", "rnnt")  # rnnt | ctc
SUPPORTED = {"as", "bn", "brx", "doi", "gu", "hi", "kn", "kok", "ks", "mai", "ml", "mni", "mr", "ne", "or", "pa", "sa",
             "sat", "sd", "ta", "te", "ur"}
ALLOWED = {"ta"}  # AUNiM only accepts Tamil here (INV-04); English goes through the device recogniser.

app = FastAPI(title="AUNiM STT (IndicConformer)")
_model = None
_error: str | None = None
_lock = threading.Lock()


def _load() -> None:
    global _model, _error
    try:
        m = AutoModel.from_pretrained(MODEL_ID, trust_remote_code=True)
        _model = m
    except Exception as exc:  # noqa: BLE001
        _error = f"{type(exc).__name__}: {exc}"[:500]


threading.Thread(target=_load, daemon=True).start()


@app.get("/health")
def health() -> dict[str, object]:
    return {"ready": _model is not None, "model": MODEL_ID, "error": _error}


def _to_wav16k(data: bytes) -> torch.Tensor:
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = Path(tmp) / "in", Path(tmp) / "out.wav"
        src.write_bytes(data)
        res = subprocess.run(["ffmpeg", "-y", "-v", "error", "-i", str(src), "-ac", "1", "-ar", "16000", str(dst)],
                             capture_output=True, timeout=60)
        if res.returncode != 0:
            raise HTTPException(400, "Could not decode audio")
        wav, sr = torchaudio.load(str(dst))
    wav = torch.mean(wav, dim=0, keepdim=True)
    if sr != 16000:
        wav = torchaudio.transforms.Resample(orig_freq=sr, new_freq=16000)(wav)
    return wav


@app.post("/transcribe")
async def transcribe(audio: UploadFile = File(...), language: str = Form("ta")) -> dict[str, object]:
    if language not in ALLOWED:
        raise HTTPException(400, f"language must be one of {sorted(ALLOWED)}")
    if _model is None:
        raise HTTPException(503, _error or "model loading")
    data = await audio.read()
    if len(data) > 8 * 1024 * 1024:
        raise HTTPException(413, "audio too large")
    wav = _to_wav16k(data)
    if wav.shape[-1] < 16000 * 0.3:
        return {"text": "", "language": language, "confidence": 0.0, "duration_ms": int(wav.shape[-1] / 16)}
    t0 = time.perf_counter()
    with _lock, torch.inference_mode():
        text = _model(wav, language, DECODER)
    if isinstance(text, (list, tuple)):
        text = text[0] if text else ""
    return {"text": str(text).strip(), "language": language, "confidence": None,
            "duration_ms": int(wav.shape[-1] / 16), "latency_ms": int((time.perf_counter() - t0) * 1000)}
