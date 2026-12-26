"""INV-04: a Thanglish reply stays in Latin script, and a re-phrased one keeps the Tamil voice."""

from __future__ import annotations

from typing import Any

from fastapi.testclient import TestClient

from aunim.ai_gateway.language import check_language, detect_language


def test_inv04_thanglish_rejects_tamil_script_with_a_latin_word() -> None:
    assert not check_language("அடுத்து ராத்திரி 9:30 மணிக்கு Bedtime.", "ta-Latn").ok
    assert check_language("Adutthu raathiri 9:30 manikku Bedtime.", "ta-Latn").ok


def test_codemix_stt_transcript_detected_as_thanglish_not_tamil() -> None:
    """A codemix-aware STT engine can transcribe Thanglish speech with some words in Tamil script
    (seen on-device: 'Meena-வை அழை'). That mixed-script output must still mirror as ta-Latn, not ta,
    or a patient who chose Thanglish gets replies back in Tamil script (25 Dec walkthrough finding)."""
    assert detect_language("Meena-வை அழை") == "ta-Latn"


def test_rephrased_thanglish_reply_is_spoken_from_the_tamil_twin(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    session = client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=setup["d"]).json()["session_id"]
    body = {"session_id": session, "text": "Meena yaaru?", "input_language": "ta-Latn"}
    plain = client.post("/v1/conversation/turns", json=body, headers=setup["d"]).json()
    llm.default = plain["reply"]["text"]  # a faithful re-phrasing
    rephrased = client.post("/v1/conversation/turns", json=body, headers=setup["d"]).json()
    assert rephrased["reply_source"] == "llm_rephrase"
    assert "ta" in {s["lang"] for s in rephrased["reply"]["segments"]}  # Latin names stay on the device voice
    repeated = client.post("/v1/conversation/turns", json={**body, "text": "thirumba sollunga"}, headers=setup["d"]).json()
    assert "ta" in {s["lang"] for s in repeated["reply"]["segments"]}  # Latin names stay on the device voice


def test_thanglish_memory_with_tamil_story_stays_in_latin(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    base = f"/v1/patients/{setup['pid']}"
    client.post(base + "/memories", headers=setup["h"], json={"title": "Beach picnic", "story": "கடற்கரையில் மாம்பழம் உண்டார்கள்."})
    session = client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=setup["d"]).json()["session_id"]
    response = client.post("/v1/conversation/turns", headers=setup["d"], json={
        "session_id": session, "text": "Beach picnic memory pathi sollunga", "input_language": "ta-Latn"
    }).json()
    assert not any("\u0b80" <= char <= "\u0bff" for char in response["reply"]["text"])
