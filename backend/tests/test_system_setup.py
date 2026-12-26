from fastapi.testclient import TestClient


def test_status_reports_not_configured_by_default(client: TestClient) -> None:
    assert client.get("/v1/system/status").json() == {"ai_configured": False}


def test_bootstrap_sets_the_key_with_no_auth_needed(client: TestClient) -> None:
    r = client.post("/v1/system/sarvam-key", json={"api_key": "sk-test-key-123"})
    assert r.status_code == 200, r.text
    assert r.json() == {"ai_configured": True}
    assert client.get("/v1/system/status").json() == {"ai_configured": True}


def test_changing_an_already_set_key_needs_a_caregiver(client: TestClient) -> None:
    client.post("/v1/system/sarvam-key", json={"api_key": "sk-first-key"})
    r = client.post("/v1/system/sarvam-key", json={"api_key": "sk-second-key"})
    assert r.status_code == 403


def test_caregiver_can_change_an_already_set_key(client: TestClient) -> None:
    client.post("/v1/system/sarvam-key", json={"api_key": "sk-first-key"})
    reg = client.post("/v1/auth/register", json={"email": "k@example.com", "password": "testpass123",
                                                  "display_name": "Karthik"})
    headers = {"Authorization": f"Bearer {reg.json()['access_token']}"}
    r = client.post("/v1/system/sarvam-key", json={"api_key": "sk-second-key"}, headers=headers)
    assert r.status_code == 200, r.text


def test_rejects_an_empty_or_too_short_key(client: TestClient) -> None:
    assert client.post("/v1/system/sarvam-key", json={"api_key": "short"}).status_code == 422


def test_production_cannot_change_server_key(client, monkeypatch):
    from types import SimpleNamespace
    import importlib

    module = importlib.import_module("aunim.system.router")
    monkeypatch.setattr(module, "get_settings", lambda: SimpleNamespace(env="production"))
    response = client.post("/v1/system/sarvam-key", json={"api_key": "test-key-12345"})
    assert response.status_code == 403
