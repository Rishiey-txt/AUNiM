# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

AUNiM is a voice companion and daily-care app for people living with dementia: one Flutter app with a **patient mode** and a **caregiver mode**, a FastAPI backend, and the Sarvam API for speech and chat (AUNiM runs no self-hosted model). Languages are Tamil (`ta`), English (`en`) and Thanglish (`ta-Latn`).

## Commands

Backend (from `backend/`, venv at `backend/.venv`, Python 3.12+; dev tools come from `pip install -e '.[dev]'`):

```bash
.venv/bin/uvicorn aunim.main:app --host 0.0.0.0 --port 8000
.venv/bin/python -m pytest
.venv/bin/python -m pytest tests/test_invariants.py -k inv03      # single test or invariant
.venv/bin/ruff check .
.venv/bin/mypy aunim
.venv/bin/alembic revision --autogenerate -m "..."                # new migration
.venv/bin/python -m aunim.seed --email ... --password ...         # fictional demo data
```

`ruff` and `mypy` do not currently pass cleanly, so compare against the existing errors rather than expecting zero.

Flutter app (from `apps/aunim_app/`):

```bash
flutter analyze
flutter test
flutter test --plain-name "patient theme meets D6"                # single test
flutter gen-l10n                                                  # after editing lib/l10n/*.arb
flutter run
flutter build web --release --base-href /app/                     # backend serves this at /app/
```

All speech and chat go through the Sarvam API (`AUNIM_SARVAM_API_KEY` in `backend/.env`); without a key the backend falls back to curated replies or the device's own voice. There are no model services to start.

## Spec and safety invariants

[context.md](context.md) is the product spec and task plan. Its section **A4 lists safety invariants INV-01..INV-14, which override every other instruction**; read them before touching the companion, scheduling, medication, SOS, authorization or logging. Each has a test tagged by ID (`test_inv03_…`). Section A5 lists changes that need the owner's decision first (weakening an invariant, changing reminder or medication state meanings, adding a third-party data processor, consent or retention behaviour, rewriting an applied migration, adding a language).

The spec is partly aspirational. The code differs in ways that matter: the caregiver UI is Flutter (not the Next.js web app in A7), the Dart API client is hand-written (`lib/core/api.dart`, not generated), and `STATUS.md` and ADRs in `docs/decisions/` do not exist. Trust the code for what is built.

`docs/implementation-handoff.md` records in-progress work and unverified items.

## Backend architecture

A modular monolith in `backend/aunim/`: each domain has `models.py`, `router.py`, `service.py`; cross-module use should go through `service.py`. A new router is registered in `main.py`, and a new models module must be imported in **both** `alembic/env.py` and the app so the tables are registered. Migrations run automatically at startup. SQLite is used on a single machine, PostgreSQL in production.

- **Authorization** (`core/authz.py`): two kinds of actor, caregiver (JWT) and paired device (`dev_…` credential). Patient-scoped routes use `require_patient(...)`. Unlinked caregivers get 404, insufficient role 403. Devices read only their own patient and write only through sync and conversation routes.
- **Time**: use `core.clock.utcnow()`, never `datetime.now()`, so tests can swap in `FakeClock`. Instants are stored in UTC (naive datetimes are rejected); schedules are local time plus the patient's IANA timezone.
- **Scheduling**: `scheduling/generator.py` expands RRULEs into durable occurrences; `scheduling/reducer.py` is a pure function deriving occurrence state from the set of reminder events, independent of arrival order. `worker/runner.py` is a DB-backed job queue (horizon generation, follow-ups, SOS escalation, weekly reports) that runs in-process by default.
- **Companion turn** (`ai_gateway/pipeline.py`, called by `conversation/router.py`): audio → STT → language detection → intent (rules first, LLM second) → a per-intent `_h_<intent>` handler → minimal context pack → reply → validators → one retry → fallback → TTS. Facts about the patient are composed from records (`fallbacks/`); the LLM only rephrases, narrates approved memories or makes small talk, and its text is used only if `validators/` pass. Medication answers are never rephrased. Actions returned to the device are checked against an allow-list. Conversation state is in memory and transcripts are not stored.
- **Speech and LLM** (`ai_gateway/adapters/speech.py`, `ai_gateway/adapters/llm.py`): both are Sarvam API calls (STT: Saaras v4, TTS: Bulbul v4 Flash, chat: `sarvam-105b-conversations`), gated on `AUNIM_SARVAM_API_KEY` being set. There is no local fallback model; tests set the key to an explicit empty string so they never reach the real API.
- **Settings**: `core/config.py`, read from `AUNIM_*` variables or `backend/.env`.

Tests (`tests/conftest.py`) use a temporary SQLite database, point the model URLs at a dead port, and provide `ScriptedLLM`, `FakeClock` and a `setup` fixture (caregiver, patient, family, paired device). Tests never need a real model.

## App and sync architecture

`lib/app.dart` routes by `AppMode` (none, caregiver `/c/…`, patient `/p/…`) held in `core/session.dart` (Riverpod); changing mode starts or stops `DeviceService` or `CaregiverInbox`. Clients talk only to the AUNiM backend (INV-12).

The patient side is offline-first. `services/device_service.dart` pulls from `/v1/sync/pull` into an on-device drift database (`core/local_db.dart`, hand-written SQL, no codegen), schedules OS notifications from it (INV-07), and queues events in an outbox pushed to `/v1/sync/events`, where they are deduplicated by client `event_id` and run through the reducer. SOS has its own priority lane and endpoint. A change to synced data usually touches the backend `sync/router.py`, `ChangeLog` recording, `local_db.dart` and `device_service.dart`.

Caregiver screens fetch through `apiGet(path)` in `features/caregiver/providers.dart` and invalidate it after writes.

Every patient-facing string must exist in `app_en.arb`, `app_ta.arb` and `app_ta_Latn.arb`. The generated `app_localizations*.dart` files are committed. The patient theme has minimum text and touch-target sizes (`PatientTokens`) enforced by tests.

Platform notes: the Android emulator reaches the host at `10.0.2.2:8000`; a physical phone needs another server address (for example `adb reverse tcp:8000 tcp:8000` and `http://127.0.0.1:8000`). Browsers ring reminders only while the tab is open and allow the microphone only on `https://` or `localhost`.
