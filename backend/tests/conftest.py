"""Test fixtures: isolated SQLite DB (schema via Alembic), controllable FakeClock, scripted LLM test double."""

from __future__ import annotations

import os
import tempfile
import uuid
from collections.abc import Iterator
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

_tmp = tempfile.mkdtemp(prefix="aunim-test-")
os.environ["AUNIM_DATABASE_URL"] = f"sqlite:///{_tmp}/test.db"
os.environ["AUNIM_MEDIA_DIR"] = f"{_tmp}/media"
os.environ["AUNIM_RUN_WORKER_IN_PROCESS"] = "false"
os.environ["AUNIM_SARVAM_API_KEY"] = ""  # explicit empty string overrides backend/.env's real key: no test
# ever reaches the real Sarvam API (an env var always wins over the .env file for the same setting).
os.environ["AUNIM_SECRET_KEY"] = "test-secret-key-not-for-production"
os.environ["AUNIM_ACCESS_TOKEN_MINUTES"] = str(7 * 24 * 60)  # tests advance the fake clock by days

import pytest  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

from aunim.ai_gateway.adapters import llm as llm_adapter  # noqa: E402
from aunim.ai_gateway.adapters.llm import LLMResult  # noqa: E402
from aunim.core import clock as clock_mod  # noqa: E402
from aunim.core.clock import FakeClock  # noqa: E402
from aunim.core.db import session_factory  # noqa: E402
from aunim.main import create_app, init_db  # noqa: E402
from aunim.system import runtime as system_runtime  # noqa: E402

init_db()
Path(f"{_tmp}/media").mkdir(parents=True, exist_ok=True)


class ScriptedLLM:
    """Test double for the Sarvam LLM adapter: returns queued replies in order (or a default)."""

    provider = "scripted"

    def __init__(self) -> None:
        self.replies: list[str] = []
        self.default = "I'm here with you."
        self.calls: list[list[dict[str, Any]]] = []
        self.up = True

    def healthy(self) -> bool:
        return self.up

    def chat(self, messages: list[dict[str, Any]], **_: Any) -> LLMResult:
        self.calls.append(messages)
        text = self.replies.pop(0) if self.replies else self.default
        return LLMResult(text=text, finish_reason="stop", latency_ms=1, model="scripted")


@pytest.fixture
def llm() -> Iterator[ScriptedLLM]:
    fake = ScriptedLLM()
    previous = llm_adapter._llm
    llm_adapter.set_llm(fake)
    yield fake
    llm_adapter.set_llm(previous)


@pytest.fixture(autouse=True)
def _reset_system_runtime() -> Iterator[None]:
    """Guard against one test's `POST /v1/system/sarvam-key` leaking a cached key into another."""
    system_runtime.set(None)
    yield
    system_runtime.set(None)


@pytest.fixture
def clock() -> Iterator[FakeClock]:
    fake = FakeClock(datetime(2026, 11, 2, 4, 0, tzinfo=UTC))  # 09:30 IST, Monday
    previous = clock_mod.get_clock()
    clock_mod.set_clock(fake)
    yield fake
    clock_mod.set_clock(previous)


@pytest.fixture
def client() -> TestClient:
    return TestClient(create_app(with_lifespan=False))


@pytest.fixture
def db() -> Iterator[Any]:
    s = session_factory()()
    yield s
    s.close()


def register(client: TestClient, name: str = "Karthik") -> dict[str, str]:
    r = client.post("/v1/auth/register", json={"email": f"{uuid.uuid4().hex[:10]}@example.com", "password": "testpass123",
                                               "display_name": name})
    assert r.status_code == 201, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def make_patient(client: TestClient, headers: dict[str, str], **kw: Any) -> str:
    body = {"display_name": "Kamala", "preferred_name": "Amma", "birth_year": 1948, **kw}
    r = client.post("/v1/patients", json=body, headers=headers)
    assert r.status_code == 201, r.text
    return str(r.json()["id"])


def pair(client: TestClient, headers: dict[str, str], pid: str) -> dict[str, str]:
    code = client.post(f"/v1/patients/{pid}/devices/pairing-codes", headers=headers).json()["code"]
    r = client.post("/v1/devices/pair", json={"code": code, "platform": "android"})
    assert r.status_code == 201, r.text
    return {"Authorization": f"Bearer {r.json()['device_token']}"}


@pytest.fixture
def setup(client: TestClient, clock: FakeClock) -> dict[str, Any]:
    """Caregiver + patient Kamala (fictional fixture, T0.5) + paired device."""
    h = register(client)
    pid = make_patient(client, h)
    meena = client.post(f"/v1/patients/{pid}/family-members",
                        json={"name": "Meena", "relationship": "daughter", "aliases": ["மீனா"]}, headers=h).json()
    karthik = client.post(f"/v1/patients/{pid}/family-members", json={"name": "Karthik", "relationship": "son"}, headers=h).json()
    d = pair(client, h, pid)
    return {"h": h, "pid": pid, "meena": meena, "karthik": karthik, "d": d}
