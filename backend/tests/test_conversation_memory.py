from aunim.conversation.memory import Summary, recalled_memory, summarize
from aunim.core.clock import utcnow
from aunim.core.db import session_factory
from tests.conftest import register


def test_inv06_summary_controls_and_clear_race(client, setup, llm):
    path = f"/v1/patients/{setup['pid']}/conversation-memory"
    assert client.get(path, headers=setup["h"]).json()["enabled"] is False
    assert client.put(path, headers=setup["h"], json={"enabled": True}).status_code == 200
    summarize(setup["pid"], "one", 1, 1, [("hello", "hello")], None)
    assert len(client.get(path, headers=setup["h"]).json()["summaries"]) == 1
    assert client.get(path, headers=register(client)).status_code == 404
    assert client.put(path, headers=setup["d"], json={"enabled": False}).status_code in (401, 403)
    client.delete(path, headers=setup["h"])
    summarize(setup["pid"], "two", 2, 1, [("hello", "hello")], None)
    assert client.get(path, headers=setup["h"]).json()["summaries"] == []


def test_inv10_recall_only_approved_current_patient_records(client, setup, llm, clock):
    path = f"/v1/patients/{setup['pid']}"
    memory = client.post(
        path + "/memories", headers=setup["h"], json={"title": "Beach trip", "story": "A trip to the beach."}
    ).json()
    client.put(path + "/conversation-memory", headers=setup["h"], json={"enabled": True})
    summarize(setup["pid"], "prior", 1, 1, [("beach", "beach")], memory["id"])
    with session_factory()() as db:
        assert recalled_memory(db, setup["pid"], "new") == memory["id"]
        assert recalled_memory(db, "other-patient", "new") is None
        row = db.get(Summary, "prior")
        row.expires_at = utcnow()
        db.commit()
        assert recalled_memory(db, setup["pid"], "new") is None
    assert client.get(path + "/conversation-memory", headers=setup["h"]).json()["summaries"] == []


def test_disable_reenable_rejects_old_summary(client, setup, llm):
    path = f"/v1/patients/{setup['pid']}/conversation-memory"
    for enabled in (True, False, True):
        client.put(path, headers=setup["h"], json={"enabled": enabled})
    summarize(setup["pid"], "old", 1, 1, [("hello", "hello")], None)
    assert client.get(path, headers=setup["h"]).json()["summaries"] == []


def test_normal_turn_resumes_approved_memory(client, setup, llm):
    base = f"/v1/patients/{setup['pid']}"
    m = client.post(
        base + "/memories", headers=setup["h"], json={"title": "Beach trip", "story": "A trip to the beach."}
    ).json()
    client.put(base + "/conversation-memory", headers=setup["h"], json={"enabled": True})
    summarize(setup["pid"], "earlier", 1, 1, [("beach", "beach")], m["id"])
    sid = client.post("/v1/conversation/sessions", headers=setup["d"], json={}).json()["session_id"]
    response = client.post(
        "/v1/conversation/turns",
        headers=setup["d"],
        json={"session_id": sid, "text": "Continue yesterday story", "input_language": "en"},
    )
    assert response.status_code == 200
    assert m["id"] in response.json()["cited_record_ids"]
    client.delete(base + "/conversation-memory", headers=setup["h"])
    response = client.post(
        "/v1/conversation/turns",
        headers=setup["d"],
        json={"session_id": sid, "text": "Continue yesterday story", "input_language": "en"},
    )
    assert m["id"] not in response.json()["cited_record_ids"]


def test_translation_requires_review_and_rejects_stale_source(client, setup, monkeypatch):
    import httpx

    class Response:
        def raise_for_status(self):
            pass

        def json(self):
            return {"translated_text": "Translated story"}

    monkeypatch.setattr(httpx, "post", lambda *args, **kw: Response())
    base = f"/v1/patients/{setup['pid']}"
    m = client.post(
        base + "/memories", headers=setup["h"], json={"title": "Trip", "story": "Original story"}
    ).json()
    d = client.post(
        base + f"/memories/{m['id']}/translate", headers=setup["h"], json={"target_language": "ta-IN"}
    ).json()
    assert client.get(base + f"/memories/{m['id']}", headers=setup["h"]).json()["story"] == "Original story"
    client.patch(base + f"/memories/{m['id']}", headers=setup["h"], json={"story": "Edited story"})
    result = client.post(base + f"/ai-drafts/{d['id']}/approve", headers=setup["h"], json={})
    assert result.status_code >= 400
