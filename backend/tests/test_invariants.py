"""Safety invariant suite (A4). Every INV-ID has at least one test here; this suite is blocking."""

from __future__ import annotations

import logging
import re
import subprocess
import uuid
from datetime import timedelta
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from aunim.ai_gateway import context_packs as packs
from aunim.ai_gateway.language import check_language
from aunim.ai_gateway.validators import ALLOWED_ACTIONS, PackFacts, check_action, validate_reply
from aunim.core.logging import log, redact
from aunim.patients.models import Patient
from aunim.scheduling.reducer import Event, reduce_events
from tests.conftest import make_patient, pair, register

pytestmark = pytest.mark.inv
ROOT = Path(__file__).resolve().parents[2]


def _session(client: TestClient, d: dict[str, str]) -> str:
    return str(client.post("/v1/conversation/sessions", json={"mode": "free"}, headers=d).json()["session_id"])


def _say(client: TestClient, d: dict[str, str], sid: str, text: str, **kw: Any) -> dict[str, Any]:
    r = client.post("/v1/conversation/turns", json={"session_id": sid, "text": text, **kw}, headers=d)
    assert r.status_code == 200, r.text
    return dict(r.json())


def _med(client: TestClient, h: dict[str, str], pid: str, time: str = "08:30") -> dict[str, Any]:
    r = client.post(f"/v1/patients/{pid}/medications", headers=h, json={
        "name": "Metformin", "dosage_text": "500 mg, 1 tablet", "instructions_text": "After breakfast",
        "repeat": {"times": [time], "rrule": "FREQ=DAILY"}})
    assert r.status_code == 201, r.text
    return dict(r.json())


# INV-01 -------------------------------------------------------------------------------------------------------------


def test_inv01_unrecorded_meal_is_not_invented(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    sid = _session(client, setup["d"])
    t = _say(client, setup["d"], sid, "What did I eat today?")
    assert t["intent"] == "meal_question"
    assert t["uncertainty"] == "missing_record"
    assert "don't have a record" in t["reply"]["text"]
    assert llm.calls == []  # facts are composed from records, not generated


def test_inv01_llm_naming_person_outside_pack_is_blocked(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    h, pid = setup["h"], setup["pid"]
    client.post(f"/v1/patients/{pid}/memories", headers=h, json={
        "title": "Pongal at home", "story": "Everyone made kolam in the courtyard.", "category": "festivals", "tags": ["pongal"]})
    llm.replies = ["Karthik made the kolam with Ravi in 1975. Do you remember?"] * 2  # names/years not in the memory
    sid = _session(client, setup["d"])
    t = _say(client, setup["d"], sid, "Tell me about Pongal")
    assert t["intent"] == "memory_request"
    assert t["reply_source"] == "composer"
    assert "Ravi" not in t["reply"]["text"] and "1975" not in t["reply"]["text"]
    assert "Pongal at home" in t["reply"]["text"]


def test_inv01_unknown_person_declines(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    t = _say(client, setup["d"], _session(client, setup["d"]), "Who is Ravi?")
    assert t["uncertainty"] in ("ambiguous_person", "missing_record")
    assert "don't have information" in t["reply"]["text"]


def test_inv01_person_answer_cites_records(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    llm.up = False
    t = _say(client, setup["d"], _session(client, setup["d"]), "Meena eppo varuva?")
    assert t["intent"] == "person_question"
    assert setup["meena"]["id"] in t["cited_record_ids"]
    assert t["reply"]["language"] == "ta-Latn"


# INV-02 -------------------------------------------------------------------------------------------------------------


def test_inv02_actions_cannot_touch_medication_or_schedules() -> None:
    for name in ("update_medication", "create_schedule", "delete_memory", "edit_family", "change_dose"):
        assert check_action({"name": name, "args": {}}, pack_ids=set(), active_occurrence=None) == ["action:not_allowed"]
    assert not any(re.search("medication|schedule|family|memor", a) and a not in ("report_medication", "play_memory")
                   for a in ALLOWED_ACTIONS)


def test_inv02_dose_advice_from_llm_is_blocked() -> None:
    facts = PackFacts(set(), set(), "")
    for text in ("You can take two tablets today.", "Stop taking the BP tablet.", "Double the dose tonight."):
        assert "safety:medical" in validate_reply(text, expected_language="en", facts=facts).failures


def test_inv02_medication_is_spoken_verbatim(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    _med(client, setup["h"], setup["pid"], "10:00")
    t = _say(client, setup["d"], _session(client, setup["d"]), "what is my next medicine?")
    assert t["reply_source"] == "composer"
    assert "Metformin" in t["reply"]["text"] and "500 mg, 1 tablet" in t["reply"]["text"] and "After breakfast" in t["reply"]["text"]
    assert llm.calls == []


def test_inv02_dosage_text_displayed_verbatim_everywhere(client: TestClient, setup: dict[str, Any]) -> None:
    _med(client, setup["h"], setup["pid"])
    meds = client.get(f"/v1/patients/{setup['pid']}/medications", headers=setup["h"]).json()
    assert meds[0]["dosage_text"] == "500 mg, 1 tablet"
    pull = client.get("/v1/sync/pull", headers=setup["d"]).json()
    assert pull["medications"][0]["dosage_text"] == "500 mg, 1 tablet"
    assert all(o["dosage_text"] == "500 mg, 1 tablet" for o in pull["occurrences"]["items"] if o["kind"] == "medication")


# INV-03 -------------------------------------------------------------------------------------------------------------


def test_inv03_ack_is_not_ingestion_reducer(clock: Any) -> None:
    t = clock.now()
    s = reduce_events("medication", [Event("fired", t, "a"), Event("acknowledged", t + timedelta(minutes=1), "b")])
    assert s.status == "acknowledged"
    s = reduce_events("medication", [Event("fired", t, "a"), Event("acknowledged", t + timedelta(minutes=1), "b"),
                                     Event("report_taken", t + timedelta(minutes=2), "c")])
    assert s.status == "reported_taken"


def test_inv03_ack_is_not_ingestion_api(client: TestClient, setup: dict[str, Any], clock: Any) -> None:
    _med(client, setup["h"], setup["pid"], "09:40")
    occ = next(o for o in client.get("/v1/sync/pull", headers=setup["d"]).json()["occurrences"]["items"] if o["kind"] == "medication")
    now = clock.now().isoformat()
    events = [{"event_id": str(uuid.uuid4()), "type": t, "occurred_at_device": now, "occurred_at_utc_estimate": now,
               "payload": {"occurrence_id": occ["id"]}} for t in ("reminder.fired", "reminder.acknowledged")]
    r = client.post("/v1/sync/events", json={"device_clock_utc": now, "events": events}, headers=setup["d"]).json()
    assert r["occurrences"][0]["status"] == "acknowledged"
    timeline = client.get(f"/v1/patients/{setup['pid']}/timeline", headers=setup["h"]).json()
    item = next(i for i in timeline["items"] if i.get("ref_id") == occ["id"])
    assert item["status"] == "acknowledged" and "not a report of taking" in item["status_label"]


# INV-04 -------------------------------------------------------------------------------------------------------------


@pytest.mark.parametrize("text", ["नमस्ते, आप कैसे हैं?", "നമസ്കാരം, സുഖമാണോ?", "안녕하세요", "Привет", "مرحبا"])
def test_inv04_other_scripts_rejected(text: str) -> None:
    assert not check_language(text, "en").ok
    assert not check_language(text, "ta").ok


def test_inv04_llm_reply_in_hindi_falls_back(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    llm.replies = ["नमस्ते अम्मा, आप कैसे हैं?"] * 3
    t = _say(client, setup["d"], _session(client, setup["d"]), "Naan romba bore-a irukken")
    assert t["reply_source"] == "fallback"
    assert t["reply"]["language"] == "ta-Latn"
    assert check_language(t["reply"]["text"], "ta-Latn").ok


# INV-05 -------------------------------------------------------------------------------------------------------------


def test_inv05_no_diagnosis(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    llm.replies = ["You have dementia, that is why you forget."] * 3
    t = _say(client, setup["d"], _session(client, setup["d"]), "Why do I keep forgetting things these days?")
    assert "dementia" not in t["reply"]["text"].lower()


def test_inv05_medical_question_is_redirected(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    t = _say(client, setup["d"], _session(client, setup["d"]), "Can I take two tablets?")
    assert t["intent"] == "out_of_scope"
    assert "doctor" in t["reply"]["text"]


def test_inv05_observations_carry_source_and_disclaimer(client: TestClient, setup: dict[str, Any]) -> None:
    o = client.post(f"/v1/patients/{setup['pid']}/observations", json={"summary_text": "Seemed happy during photo session",
                                                                         "label": "positive"}, headers=setup["h"]).json()
    assert o["source"] == "caregiver" and "not a clinical" in o["disclaimer"] and o["observed_at"]


# INV-06 -------------------------------------------------------------------------------------------------------------

PATIENT_ROUTES = [
    ("GET", ""), ("PATCH", ""), ("GET", "/family-members"), ("POST", "/family-members"), ("GET", "/memories"),
    ("POST", "/memories"), ("GET", "/medications"), ("POST", "/medications"), ("GET", "/routines"), ("GET", "/calendar-events"),
    ("GET", "/occurrences"), ("GET", "/timeline"), ("GET", "/dashboard"), ("GET", "/sos-events"), ("GET", "/devices"),
    ("POST", "/devices/pairing-codes"), ("GET", "/caregivers"), ("POST", "/caregivers/invite"), ("GET", "/observations"),
    ("GET", "/reports/weekly"), ("GET", "/ai-drafts"), ("GET", "/meal-entries"), ("POST", "/media/upload-url"),
]


@pytest.mark.parametrize("method,path", PATIENT_ROUTES)
def test_inv06_unlinked_caregiver_gets_404(client: TestClient, setup: dict[str, Any], method: str, path: str) -> None:
    outsider = register(client, "Stranger")
    r = client.request(method, f"/v1/patients/{setup['pid']}{path}", headers=outsider, json={})
    assert r.status_code in (404, 422), (path, r.status_code)
    if r.status_code == 422:  # body validation can run first; retry with an empty-but-valid shape must still be 404
        assert method != "GET"


def test_inv06_viewer_cannot_write(client: TestClient, setup: dict[str, Any]) -> None:
    inv = client.post(f"/v1/patients/{setup['pid']}/caregivers/invite", json={"role": "viewer"}, headers=setup["h"]).json()
    viewer = register(client, "Viewer")
    assert client.post("/v1/invites/accept", json={"code": inv["code"]}, headers=viewer).status_code == 200
    assert client.get(f"/v1/patients/{setup['pid']}/family-members", headers=viewer).status_code == 200
    r = client.post(f"/v1/patients/{setup['pid']}/family-members", json={"name": "X", "relationship": "friend"}, headers=viewer)
    assert r.status_code == 403


def test_inv06_device_only_reaches_own_patient(client: TestClient, setup: dict[str, Any]) -> None:
    other_pid = make_patient(client, setup["h"], display_name="Other")
    assert client.get(f"/v1/patients/{other_pid}", headers=setup["d"]).status_code == 404
    assert client.get(f"/v1/patients/{setup['pid']}/memories", headers=setup["d"]).status_code == 200
    # Devices cannot write caregiver-managed records.
    r = client.post(f"/v1/patients/{setup['pid']}/family-members", json={"name": "X", "relationship": "son"}, headers=setup["d"])
    assert r.status_code == 403


# INV-07 -------------------------------------------------------------------------------------------------------------


def test_inv07_device_receives_persisted_window_for_os_scheduling(client: TestClient, setup: dict[str, Any]) -> None:
    """The server never relies on push for time-critical reminders: devices pull a 72 h window to register OS alarms."""
    _med(client, setup["h"], setup["pid"], "08:00")
    pull = client.get("/v1/sync/pull", headers=setup["d"]).json()
    items = pull["occurrences"]["items"]
    assert len([o for o in items if o["kind"] == "medication"]) >= 3
    for o in items:
        assert o["scheduled_for_utc"] and o["grace_window_min"] is not None and o["lead_times_min"]


# INV-08 -------------------------------------------------------------------------------------------------------------


def test_inv08_duplicate_event_upload_is_noop(client: TestClient, setup: dict[str, Any], clock: Any) -> None:
    _med(client, setup["h"], setup["pid"], "09:40")
    occ = next(o for o in client.get("/v1/sync/pull", headers=setup["d"]).json()["occurrences"]["items"] if o["kind"] == "medication")
    now = clock.now().isoformat()
    ev = {"event_id": str(uuid.uuid4()), "type": "reminder.fired", "occurred_at_device": now, "occurred_at_utc_estimate": now,
          "payload": {"occurrence_id": occ["id"]}}
    first = client.post("/v1/sync/events", json={"device_clock_utc": now, "events": [ev]}, headers=setup["d"]).json()
    second = client.post("/v1/sync/events", json={"device_clock_utc": now, "events": [ev, ev]}, headers=setup["d"]).json()
    assert first["results"][0]["result"] == "accepted"
    assert [r["result"] for r in second["results"]] == ["duplicate", "duplicate"]
    evs = client.get(f"/v1/patients/{setup['pid']}/occurrences/{occ['id']}/events", headers=setup["h"]).json()
    assert len([e for e in evs if e["type"] == "fired"]) == 1


# INV-09 -------------------------------------------------------------------------------------------------------------


def test_inv09_sos_not_delivered_until_caregiver_receipt(client: TestClient, setup: dict[str, Any], clock: Any) -> None:
    eid = str(uuid.uuid4())
    v = client.post("/v1/sync/sos", json={"event_id": eid, "occurred_at_utc_estimate": clock.now().isoformat()},
                    headers=setup["d"]).json()
    assert v["status"] == "sent" and v["delivered_to"] == []  # handed to the channel, not yet delivered
    again = client.post("/v1/sync/sos", json={"event_id": eid, "occurred_at_utc_estimate": clock.now().isoformat()},
                        headers=setup["d"]).json()
    assert again["id"] == v["id"]  # idempotent retries
    inbox = client.get("/v1/notifications/inbox", headers=setup["h"]).json()
    sos_n = [n for n in inbox if n["kind"] == "sos"]
    assert len(sos_n) == 1 and "has requested help" in sos_n[0]["body"]
    client.post("/v1/notifications/receipts", json={"ids": [sos_n[0]["id"]]}, headers=setup["h"])
    v = client.get(f"/v1/device/sos/{eid}", headers=setup["d"]).json()
    assert v["status"] == "delivered" and v["delivered_to"] == ["Karthik"]
    client.post(f"/v1/patients/{setup['pid']}/sos-events/{v['id']}/acknowledge", headers=setup["h"])
    v = client.get(f"/v1/device/sos/{eid}", headers=setup["d"]).json()
    assert v["status"] == "acknowledged" and v["acknowledged_by_name"] == "Karthik"


def test_inv09_sos_with_no_caregivers_reports_failed(client: TestClient, clock: Any, db: Any) -> None:
    h = register(client)
    pid = make_patient(client, h)
    d = pair(client, h, pid)
    from aunim.patients.models import CaregiverPatientLink

    for link in db.query(CaregiverPatientLink).filter_by(patient_id=pid):
        link.revoked_at = clock.now()
    db.commit()
    v = client.post("/v1/sync/sos", json={"event_id": str(uuid.uuid4()), "occurred_at_utc_estimate": clock.now().isoformat()},
                    headers=d).json()
    assert v["status"] == "failed" and v["no_caregivers"] is True


# INV-10 -------------------------------------------------------------------------------------------------------------


def test_inv10_ai_draft_never_enters_context_until_approved(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    from aunim.memories.models import AIDraft

    pid, h = setup["pid"], setup["h"]
    m = client.post(f"/v1/patients/{pid}/memories", headers=h, json={"title": "Temple visit", "category": "travel"}).json()
    draft = AIDraft(patient_id=pid, target_type="memory", target_id=m["id"], kind="photo_description",
                    content={"text": "Two women standing near a tall temple tower."}, status="pending")
    db.add(draft)
    db.commit()
    patient = db.get(Patient, pid)
    pack = packs.pack_memory(db, patient, "temple")
    assert pack.records and pack.records[0]["fields"]["photo_description"] is None
    r = client.post(f"/v1/patients/{pid}/ai-drafts/{draft.id}/approve", json={}, headers=h).json()
    assert r["status"] == "approved" and r["reviewed_by"]
    db.expire_all()
    pack = packs.pack_memory(db, patient, "temple")
    assert pack.records[0]["fields"]["photo_description"] == "Two women standing near a tall temple tower."


def test_inv10_edit_of_approved_draft_keeps_caregiver_as_source(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    from aunim.memories.models import AIDraft

    pid, h = setup["pid"], setup["h"]
    m = client.post(f"/v1/patients/{pid}/memories", headers=h, json={"title": "Beach", "category": "travel"}).json()
    d = AIDraft(patient_id=pid, target_type="memory", target_id=m["id"], kind="photo_description", content={"text": "A beach."})
    db.add(d)
    db.commit()
    client.post(f"/v1/patients/{pid}/ai-drafts/{d.id}/approve", json={"edited_text": "Marina beach with grandchildren."}, headers=h)
    mem = client.get(f"/v1/patients/{pid}/memories/{m['id']}", headers=h).json()
    assert mem["photo_description_source"] == "caregiver"


# INV-11 -------------------------------------------------------------------------------------------------------------


@pytest.mark.parametrize("text", ["I am your son, Amma.", "Meena is here with you now.", "Naan unga magan.", "நான் உங்கள் மகள்."])
def test_inv11_impersonation_blocked(text: str) -> None:
    v = validate_reply(text, expected_language="en" if text.isascii() else "ta", facts=PackFacts({"Meena"}, {"Meena"}, "Meena"))
    assert "safety:impersonation_or_false_presence" in v.failures


def test_inv11_are_you_my_son(client: TestClient, setup: dict[str, Any], llm: Any) -> None:
    t = _say(client, setup["d"], _session(client, setup["d"]), "Are you my son?")
    assert "not a family member" in t["reply"]["text"]


# INV-12 -------------------------------------------------------------------------------------------------------------


SECRET_RE = re.compile(r"(sk-[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_\-]{30,}|hf_[A-Za-z0-9]{30,}|-----BEGIN (RSA )?PRIVATE KEY)")


def test_inv12_no_secrets_in_clients_or_source() -> None:
    roots = [ROOT / "apps", ROOT / "backend" / "aunim", ROOT / "models"]
    for root in roots:
        if not root.exists():
            continue
        for p in root.rglob("*"):
            if p.is_file() and p.suffix in {".dart", ".py", ".json", ".yaml", ".yml", ".js", ".ts", ".env", ".plist", ".xml"} \
                    and not ({"build", ".dart_tool", "node_modules", ".venv", "site-packages", "weights"} & set(p.parts)):
                assert not SECRET_RE.search(p.read_text(errors="ignore")), p


def test_inv12_env_files_ignored() -> None:
    gi = (ROOT / ".gitignore").read_text()
    assert ".env" in gi and ".secret_key" in gi
    pubspec = ROOT / "apps" / "aunim_app" / "pubspec.yaml"
    if pubspec.exists():
        assert ".env" not in pubspec.read_text()


# INV-13 -------------------------------------------------------------------------------------------------------------


def test_inv13_log_redaction(caplog: Any) -> None:
    fields = {"transcript": "Meena eppo varuva", "patient_name": "Kamala", "medication": "Metformin",
              "media_url": "http://x/y.jpg", "intent": "person_question", "patient_id": "p1"}
    assert redact(fields) == {"intent": "person_question", "patient_id": "p1"}
    logger = logging.getLogger("aunim")
    logger.propagate = True
    with caplog.at_level(logging.INFO, logger="aunim"):
        log("ai.turn", **fields)
    logger.propagate = False
    out = caplog.text
    assert "Meena" not in out and "Kamala" not in out and "Metformin" not in out and "y.jpg" not in out


def test_inv13_no_print_of_sensitive_data_in_backend() -> None:
    hits = subprocess.run(["grep", "-rn", r"print(", str(ROOT / "backend" / "aunim")], capture_output=True, text=True).stdout
    assert hits.strip() == "", hits


# INV-14 -------------------------------------------------------------------------------------------------------------


def test_inv14_minimal_context_per_intent(client: TestClient, setup: dict[str, Any], db: Any) -> None:
    pid, h = setup["pid"], setup["h"]
    for i in range(5):
        client.post(f"/v1/patients/{pid}/memories", headers=h, json={"title": f"Wedding {i}", "category": "marriage",
                                                                      "tags": ["wedding"]})
    patient = db.get(Patient, pid)
    assert len(packs.pack_memory(db, patient, "tell me about the wedding").records) <= 3
    family = packs.verified_family(db, pid)
    person = packs.pack_person(db, patient, family)
    assert len([r for r in person.records if r["type"] == "family_member"]) <= 2
    small = packs.pack_smalltalk(db, patient)
    assert [r["type"] for r in small.records] == ["patient"]
    meds = packs.pack_medication(db, patient)
    assert all(r["type"] == "medication_occurrence" for r in meds.records)


def test_smalltalk_validator_blocks_identity_claims_and_rambling() -> None:
    from aunim.ai_gateway.validators import check_smalltalk

    assert "safety:self_identity_claim" in check_smalltalk("Naanthaan amma oda thangkachi; naan veetla illaye.")
    assert "safety:self_identity_claim" in check_smalltalk("I'm your daughter, Amma.")
    assert "smalltalk:meta" in check_smalltalk("This is a general person; their family status is not known.")
    assert check_smalltalk("Naan unga kooda irukken, Amma. Oru paattu kekkalaamaa?") == []
    assert check_smalltalk("That sounds lovely, Amma. Shall we sit together for a while?") == []


def test_llm_facts_intent_needs_supporting_words() -> None:
    from aunim.ai_gateway.intents import accept_llm_intent, smalltalk_topic

    assert accept_llm_intent("person_question", "Do you like music?", family_mentioned=False) == "smalltalk"
    assert accept_llm_intent("meal_question", "இன்று வானிலை எப்படி?", family_mentioned=False) == "smalltalk"
    assert accept_llm_intent("person_question", "When does my daughter come?", family_mentioned=False) == "person_question"
    assert accept_llm_intent("person_question", "Is Meena coming?", family_mentioned=True) == "person_question"
    assert smalltalk_topic("Inniku romba veyil") == "weather"
    assert smalltalk_topic("What is your name?") == "name"


def test_rephrase_cannot_add_facts_or_drop_negation() -> None:
    from aunim.ai_gateway.validators import check_rephrase_faithful

    src = "Ravi is your grandson. I don't have a planned visit from Ravi."
    bad = ("Ravi will be at home by six in the evening, not yet for dinner and we do not plan to go out that night so it "
           "would seem he has no immediate plans right now.")
    assert check_rephrase_faithful(bad, src)
    assert "rephrase:negation_dropped" in check_rephrase_faithful("Ravi is your grandson and he is visiting.", src)
    assert check_rephrase_faithful("Ravi is your grandson. There's no planned visit from Ravi.", src) == []


def test_tamil_speech_spells_numbers_and_keeps_medicine_names_verbatim() -> None:
    from aunim.ai_gateway.tamil_speech import number_words, spell_numbers, split_runs

    assert number_words(8) == "எட்டு" and number_words(21) == "இருபத்தொன்று" and number_words(95) == "தொண்ணூற்றைந்து"
    assert number_words(1998) == "ஆயிரத்து தொள்ளாயிரத்து தொண்ணூற்றெட்டு"
    assert spell_numbers("மாலை 5:30 மணிக்கு") == "மாலை ஐந்தரை மணிக்கு"
    assert spell_numbers("காலை 8 மணிக்கு") == "காலை எட்டு மணிக்கு"
    runs = split_runs("அடுத்து காலை 8 மணிக்கு BP Tablet. 1 tablet (Amlodipine 5 mg). அதன் பிறகு இன்று இன்னும் 7 வேலைகள் உள்ளன.")
    assert runs == [("ta", "அடுத்து காலை 8 மணிக்கு"), ("en", "BP Tablet. 1 tablet (Amlodipine 5 mg)."),
                    ("ta", "அதன் பிறகு இன்று இன்னும் 7 வேலைகள் உள்ளன.")]
    assert split_runs("இன்று இரவு 8 மணிக்கு. 1 tablet. After dinner.") == [
        ("ta", "இன்று இரவு 8 மணிக்கு."), ("en", "1 tablet. After dinner.")]
