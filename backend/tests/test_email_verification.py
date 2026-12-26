from datetime import timedelta

from sqlalchemy import select

from aunim.auth import email_verification
from aunim.auth.models import User
from aunim.core.clock import utcnow
from aunim.core.config import get_settings


def test_email_ownership_flow(client, monkeypatch, db):
    settings = get_settings()
    monkeypatch.setattr(settings, "email_verification_required", True)
    monkeypatch.setattr(settings, "smtp_host", "smtp.example.com")
    monkeypatch.setattr(settings, "smtp_from", "demo@example.com")
    links = []
    monkeypatch.setattr(email_verification, "deliver", lambda email, token: links.append((email, token)))
    credentials = {"email": "verify-test@example.com", "password": "initial-pass123"}
    result = client.post("/v1/auth/register", json={**credentials, "display_name": "Test"})
    assert result.status_code == 201
    assert result.json() == {"verification_required": True}
    assert client.post("/v1/auth/login", json=credentials).json()["error"]["code"] == "email_unverified"
    assert len(links) == 1
    token = links[0][1]
    assert client.get("/v1/auth/verify-email").status_code == 200
    assert client.post("/v1/auth/verify-email", json={"token": token, "password": "owner-pass123"}).status_code == 200
    assert client.post("/v1/auth/verify-email", json={"token": token, "password": "other-pass123"}).status_code == 400
    assert client.post("/v1/auth/login", json=credentials).status_code == 401
    assert client.post("/v1/auth/login", json={**credentials, "password": "owner-pass123"}).status_code == 200


def test_expired_link_and_resend(client, monkeypatch, db):
    settings = get_settings()
    monkeypatch.setattr(settings, "email_verification_required", True)
    monkeypatch.setattr(settings, "smtp_host", "smtp.example.com")
    monkeypatch.setattr(settings, "smtp_from", "demo@example.com")
    links = []
    monkeypatch.setattr(email_verification, "deliver", lambda email, token: links.append(token))
    client.post("/v1/auth/register", json={"email": "expired-test@example.com", "password": "initial-pass123", "display_name": "Test"})
    user = db.scalar(select(User).where(User.email == "expired-test@example.com"))
    user.email_token_expires_at = utcnow() - timedelta(seconds=1)
    user.email_sent_at = utcnow() - timedelta(minutes=2)
    db.commit()
    assert client.post("/v1/auth/verify-email", json={"token": links[0], "password": "owner-pass123"}).status_code == 400
    assert client.post("/v1/auth/resend-verification", json={"email": user.email}).status_code == 200
    assert len(links) == 2
    assert client.post("/v1/auth/resend-verification", json={"email": user.email}).status_code == 200
    assert len(links) == 2
    assert client.post("/v1/auth/verify-email", json={"token": links[1], "password": "owner-pass123"}).status_code == 200


def test_missing_smtp_fails_closed(client, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "email_verification_required", True)
    monkeypatch.setattr(settings, "smtp_host", "")
    response = client.post("/v1/auth/register", json={"email": "missing-mail@example.com", "password": "initial-pass123", "display_name": "Test"})
    assert response.status_code == 503
