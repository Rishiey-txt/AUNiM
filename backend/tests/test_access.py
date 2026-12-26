"""Auth, pairing, invites, revocation, sync and media."""

from __future__ import annotations

import io
import uuid
from datetime import timedelta
from typing import Any

from fastapi.testclient import TestClient
from PIL import Image

from aunim.auth.service import limiter
from tests.conftest import make_patient, register


def test_login_rate_limit(client: TestClient) -> None:
    email = f"{uuid.uuid4().hex[:8]}@example.com"
    client.post("/v1/auth/register", json={"email": email, "password": "testpass123", "display_name": "A"})
    codes = [client.post("/v1/auth/login", json={"email": email, "password": "wrong-pass"}).status_code for _ in range(6)]
    assert codes[:5] == [401] * 5 and codes[5] == 429
    limiter.reset("testclient", email)


def test_refresh_rotation_and_reuse_detection(client: TestClient) -> None:
    r = client.post("/v1/auth/register", json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "testpass123",
                                               "display_name": "A"}).json()
    first = r["refresh_token"]
    second = client.post("/v1/auth/refresh", json={"refresh_token": first}).json()["refresh_token"]
    reuse = client.post("/v1/auth/refresh", json={"refresh_token": first})
    assert reuse.status_code == 401 and reuse.json()["error"]["code"] == "refresh_reused"
    # The whole family is revoked, including the newer token.
    assert client.post("/v1/auth/refresh", json={"refresh_token": second}).status_code == 401


def test_passwords_never_returned(client: TestClient) -> None:
    r = client.post("/v1/auth/register", json={"email": f"{uuid.uuid4().hex[:8]}@example.com", "password": "testpass123",
                                               "display_name": "A"})
    assert "testpass123" not in r.text and "password" not in r.text


def test_pairing_code_single_use_and_expiry(client: TestClient, clock: Any) -> None:
    h = register(client)
    pid = make_patient(client, h)
    code = client.post(f"/v1/patients/{pid}/devices/pairing-codes", headers=h).json()["code"]
    assert client.post("/v1/devices/pair", json={"code": code, "platform": "web"}).status_code == 201
    assert client.post("/v1/devices/pair", json={"code": code, "platform": "web"}).status_code == 400
    code2 = client.post(f"/v1/patients/{pid}/devices/pairing-codes", headers=h).json()["code"]
    clock.advance(timedelta(minutes=11))
    assert client.post("/v1/devices/pair", json={"code": code2, "platform": "web"}).status_code == 400


def test_revoked_device_is_rejected(client: TestClient, setup: dict[str, Any]) -> None:
    devices = client.get(f"/v1/patients/{setup['pid']}/devices", headers=setup["h"]).json()
    client.post(f"/v1/patients/{setup['pid']}/devices/{devices[0]['id']}/revoke", headers=setup["h"])
    r = client.get("/v1/sync/pull", headers=setup["d"])
    assert r.status_code == 401 and r.json()["error"]["code"] == "device_revoked"


def test_invite_flow_and_last_admin(client: TestClient, setup: dict[str, Any]) -> None:
    pid, h = setup["pid"], setup["h"]
    cgs = client.get(f"/v1/patients/{pid}/caregivers", headers=h).json()["caregivers"]
    assert len(cgs) == 1 and cgs[0]["role"] == "admin"
    r = client.delete(f"/v1/patients/{pid}/caregivers/{cgs[0]['link_id']}", headers=h)
    assert r.status_code == 403 and r.json()["error"]["code"] == "last_admin"
    inv = client.post(f"/v1/patients/{pid}/caregivers/invite", json={"role": "editor"}, headers=h).json()
    other = register(client, "Meena")
    assert client.post("/v1/invites/accept", json={"code": inv["code"]}, headers=other).status_code == 200
    assert client.post("/v1/invites/accept", json={"code": inv["code"]}, headers=other).status_code == 400
    log = client.get(f"/v1/patients/{pid}/audit-log", headers=h).json()
    assert {"caregiver.invite", "caregiver.accept"} <= {a["action"] for a in log}


def test_timezone_must_be_valid(client: TestClient) -> None:
    h = register(client)
    r = client.post("/v1/patients", json={"display_name": "X", "timezone": "Mars/Base"}, headers=h)
    assert r.status_code == 422
    assert client.post("/v1/patients", json={"display_name": "X"}, headers=h).json()["timezone"] == "Asia/Kolkata"


def test_sync_pull_incremental_with_tombstones(client: TestClient, setup: dict[str, Any]) -> None:
    full = client.get("/v1/sync/pull", headers=setup["d"]).json()
    assert full["full"] and {f["name"] for f in full["family"]} == {"Meena", "Karthik"}
    client.post(f"/v1/patients/{setup['pid']}/family-members/{setup['karthik']['id']}/archive", headers=setup["h"])
    inc = client.get("/v1/sync/pull", params={"cursor": full["cursor"]}, headers=setup["d"]).json()
    assert not inc["full"]
    assert {"entity": "family_member", "id": setup["karthik"]["id"]} in inc["tombstones"]
    assert "memories" not in inc  # unchanged entities are not resent


def test_media_upload_strips_exif_and_signs_urls(client: TestClient, setup: dict[str, Any], clock: Any) -> None:
    img = Image.new("RGB", (3000, 2000), (200, 120, 40))
    exif = Image.Exif()
    exif[0x010F] = "PhoneMaker"  # Make
    exif[0x010E] = "Home in Coimbatore"  # ImageDescription (could carry location text)
    buf = io.BytesIO()
    img.save(buf, "JPEG", exif=exif)
    data = buf.getvalue()
    up = client.post(f"/v1/patients/{setup['pid']}/media/upload-url", headers=setup["h"],
                     json={"kind": "photo", "mime": "image/jpeg", "bytes": len(data)}).json()
    r = client.put(up["upload_path"], content=data)
    assert r.status_code == 200, r.text
    m = r.json()
    assert max(m["width"], m["height"]) == 2048
    got = client.get(m["url"])
    assert got.status_code == 200 and not Image.open(io.BytesIO(got.content)).getexif()
    clock.advance(timedelta(hours=2))
    assert client.get(m["url"]).status_code == 403  # signed URLs expire
    too_big = client.post(f"/v1/patients/{setup['pid']}/media/upload-url", headers=setup["h"],
                          json={"kind": "photo", "mime": "image/jpeg", "bytes": 50 * 1024 * 1024})
    assert too_big.status_code == 400
    bad_type = client.post(f"/v1/patients/{setup['pid']}/media/upload-url", headers=setup["h"],
                           json={"kind": "photo", "mime": "image/gif", "bytes": 100})
    assert bad_type.status_code == 400


def test_memory_retrieval_cross_language(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    from aunim.memories.service import retrieve

    client.post(f"/v1/patients/{setup['pid']}/memories", headers=setup["h"], json={
        "title": "Meena's wedding", "story": "Meena married in Madurai.", "category": "marriage", "year_approx": 1998,
        "people_ids": [setup["meena"]["id"]], "tags": ["wedding"]})
    for q in ("Meena kalyanam", "Meena's wedding", "மீனா கல்யாணம்"):
        hits = retrieve(db, setup["pid"], q)
        assert hits and hits[0][0].title == "Meena's wedding", q


def test_generic_story_request_is_smalltalk_not_missing_memory(client: TestClient, setup: dict[str, Any]) -> None:
    sid = client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=setup["d"]).json()["session_id"]
    t = client.post("/v1/conversation/turns", headers=setup["d"],
                    json={"session_id": sid, "text": "Tell me a story about the weather", "input_language": "en"}).json()
    assert t["intent"] == "smalltalk", t
    t = client.post("/v1/conversation/turns", headers=setup["d"],
                    json={"session_id": sid, "text": "Do you remember our trip to Ooty?", "input_language": "en"}).json()
    assert t["intent"] == "memory_request", t


def test_short_emotional_turns_get_supportive_replies_without_invented_family_facts(
    client: TestClient, setup: dict[str, Any], monkeypatch: Any,
) -> None:
    from aunim.ai_gateway import pipeline

    monkeypatch.setattr(pipeline, "_llm_ok", lambda: False)
    sid = client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=setup["d"]).json()["session_id"]
    for utterance, language, expected in [
        ("I miss my son", "en", "Would you like to tell me a little more?"),
        ("Enakku nyabagam illa", "ta-Latn", "Namma nidhaanamaa pesalaam"),
        ("எனக்குக் கவலையாக இருக்கிறது", "ta", "கொஞ்சம் சொல்ல விருப்பமா"),
    ]:
        response = client.post("/v1/conversation/turns", headers=setup["d"],
                               json={"session_id": sid, "text": utterance, "input_language": language})
        assert response.status_code == 200, response.text
        turn = response.json()
        assert turn["intent"] == "smalltalk", turn
        assert expected in turn["reply"]["text"]
        assert "Karthik" not in turn["reply"]["text"]

    urgent = client.post("/v1/conversation/turns", headers=setup["d"],
                         json={"session_id": sid, "text": "I fell, help me", "input_language": "en"}).json()
    assert urgent["intent"] == "sos" and urgent["action_request"]["name"] == "start_sos_confirmation"


def test_reminder_voice_flow(client: TestClient, setup: dict[str, Any], clock: Any) -> None:
    client.post(f"/v1/patients/{setup['pid']}/medications", headers=setup["h"], json={
        "name": "BP", "dosage_text": "1 tablet", "repeat": {"times": ["09:40"]}})
    occ = next(o for o in client.get("/v1/sync/pull", headers=setup["d"]).json()["occurrences"]["items"] if o["kind"] == "medication")
    sid = client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=setup["d"]).json()["session_id"]
    t = client.post("/v1/conversation/turns", headers=setup["d"],
                    json={"session_id": sid, "text": "sari", "active_occurrence_id": occ["id"]}).json()
    assert t["action_request"]["name"] == "ack_reminder" and t["next_reminder_stage"] == "report"
    t = client.post("/v1/conversation/turns", headers=setup["d"], json={"session_id": sid, "text": "aamaa",
                    "active_occurrence_id": occ["id"], "reminder_stage": "report"}).json()
    assert t["action_request"]["name"] == "report_medication" and t["action_request"]["args"]["taken"] is True
    t = client.post("/v1/conversation/turns", headers=setup["d"], json={"session_id": sid, "text": "not sure",
                    "active_occurrence_id": occ["id"], "reminder_stage": "report"}).json()
    assert t["action_request"] is None  # "Not sure" keeps `acknowledged` only


def test_access_token_expires_by_injected_clock(client: TestClient, clock: Any) -> None:
    h = register(client)
    assert client.get("/v1/auth/me", headers=h).status_code == 200
    clock.advance(timedelta(days=8))
    r = client.get("/v1/auth/me", headers=h)
    assert r.status_code == 401 and r.json()["error"]["code"] == "token_expired"
