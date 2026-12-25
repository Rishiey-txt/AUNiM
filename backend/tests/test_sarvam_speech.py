import base64
from types import SimpleNamespace

import httpx
import pytest

from aunim.ai_gateway.adapters import speech


def _settings(tmp_path, api_key="test-key"):
    return SimpleNamespace(sarvam_api_key=api_key, sarvam_base_url="https://api.sarvam.ai",
                            sarvam_timeout_seconds=3, media_dir=tmp_path / "media")


def test_sarvam_stt_and_tts(monkeypatch, tmp_path):
    settings = _settings(tmp_path)
    monkeypatch.setattr(speech, "get_settings", lambda: settings)
    calls = []

    def post(url, **kwargs):
        calls.append((url, kwargs))
        body = {"transcript": "Meena-வை அழை"} if url.endswith("speech-to-text") else {
            "audios": [base64.b64encode(b"wav-bytes").decode()]}
        return httpx.Response(200, json=body, request=httpx.Request("POST", url))

    monkeypatch.setattr(speech.httpx, "post", post)

    stt = speech.SarvamSTT()
    result = stt.transcribe(b"audio", "audio/mp4", "ta-Latn")
    assert result.engine == "saaras:v4"
    assert result.text == "Meena-வை அழை"
    assert calls[0][1]["data"]["mode"] == "codemix"

    tts = speech.SarvamTTS()
    key = tts.synthesize("வணக்கம்")
    assert tts.path(key).read_bytes() == b"wav-bytes"
    assert tts.synthesize("வணக்கம்") == key  # cache hit: no second network call
    assert len(calls) == 2


def test_sarvam_unavailable_without_api_key(monkeypatch, tmp_path):
    settings = _settings(tmp_path, api_key="")
    monkeypatch.setattr(speech, "get_settings", lambda: settings)
    assert speech.SarvamSTT().healthy() is False
    assert speech.SarvamTTS().healthy() is False


def test_sarvam_stt_raises_on_http_error(monkeypatch, tmp_path):
    settings = _settings(tmp_path)
    monkeypatch.setattr(speech, "get_settings", lambda: settings)

    def post(url, **kwargs):
        return httpx.Response(503, json={"error": "down"}, request=httpx.Request("POST", url))

    monkeypatch.setattr(speech.httpx, "post", post)
    with pytest.raises(speech.SpeechUnavailable):
        speech.SarvamSTT().transcribe(b"audio", "audio/mp4", "ta")
