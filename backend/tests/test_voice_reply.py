from types import SimpleNamespace

from aunim.ai_gateway import pipeline


def test_english_reply_returns_playable_audio(monkeypatch):
    class Voice:
        def healthy(self):
            return True

        def synthesize(self, text, **kwargs):
            assert text == "Hello Amma"
            assert kwargs["language"] == "en-IN"
            return "cached-audio"

    monkeypatch.setattr(pipeline, "get_tts", Voice)
    monkeypatch.setattr(pipeline, "sign_path", lambda path, ttl: path)
    out = pipeline.TurnOutput(
        intent="smalltalk", intent_source="test", input_language="en", reply_language="en",
        text="Hello Amma", tts_text="Hello Amma", tts_language="en", reply_source="llm",
        cited=[], uncertainty="", action=None, validator_results={}, latency_ms={},
    )
    segments = pipeline.synthesize_segments(out, SimpleNamespace(speech_rate="slow"))
    assert segments[0]["audio_url"] == "/v1/conversation/tts/cached-audio"


def test_english_reply_keeps_device_fallback_when_voice_unavailable(monkeypatch):
    monkeypatch.setattr(pipeline, "get_tts", lambda: SimpleNamespace(healthy=lambda: False))
    out = pipeline.TurnOutput(
        intent="smalltalk", intent_source="test", input_language="en", reply_language="en",
        text="Hello Amma", tts_text="Hello Amma", tts_language="en", reply_source="llm",
        cited=[], uncertainty="", action=None, validator_results={}, latency_ms={},
    )
    segments = pipeline.synthesize_segments(out, SimpleNamespace(speech_rate="slow"))
    assert segments[0]["device_tts"]["text"] == "Hello Amma"
