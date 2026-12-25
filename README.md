# AUNiM v2 — An AI Companion for Brighter Days

One Flutter app (Android, iOS, web, macOS, Windows, Linux) with a **patient mode** and a **caregiver mode**, backed by FastAPI. All speech and chat go through the Sarvam API — there is no self-hosted or local-only model. Spec: [context.md](context.md).

Set `AUNIM_SARVAM_API_KEY` in `backend/.env` (Saaras v4 for recognition, Bulbul v4 Flash for audio, `sarvam-105b-conversations` for chat), or set it from the app's own first-run setup screen, which stores it on the backend. Put the key on the backend, never in the Flutter app. The phone must reach FastAPI either way. A physical Android phone must use a backend address it can reach, since `10.0.2.2` works only in an emulator.

## Run it

```bash
# 1. Backend (http://localhost:8000; also serves the web app at /app/)
cd backend && .venv/bin/uvicorn aunim.main:app --host 0.0.0.0 --port 8000

# 2. Companion LLM — Tamil-LM-2B via llama.cpp (needs `brew install llama.cpp`, weights in models/weights)
models/llm/run.sh

# 3. Speech services (gated on Hugging Face: accept terms, then `hf auth login`; first start downloads ~1.5 GB).
#    Both need Python 3.11+ and the system ffmpeg. IndicF5 runs on the Mac GPU (MPS), 16 steps (TTS_NFE_STEPS), ~6 s per
#    sentence on an M4; Tamil replies always wait for IndicF5 (device voice only if it is down or exceeds TTS_BUDGET_SECONDS=60); audio is cached.
cd models/stt_service && .venv/bin/uvicorn app:app --port 8082   # IndicConformer (Tamil STT)
cd models/tts_service && .venv/bin/uvicorn app:app --port 8083   # IndicF5 (Tamil TTS)

# 4. Web build (rebuild after app changes)
cd apps/aunim_app && flutter build web --release --base-href /app/

# Phone/tablet: flutter run (Android emulator reaches the host at 10.0.2.2:8000)
```

Android builds need compileSdk 37 (AGP 9.5, Gradle 9.6 — already configured). iOS/macOS builds need full Xcode selected and its
license accepted once: `sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept`.

Fictional demo data: `cd backend && .venv/bin/python -m aunim.seed --email ... --password ...` (see `shared/fixtures/`).

## Use it in a browser

The backend serves the web app itself, so there is nothing else to host: build it once (step 4 above), start the backend,
and open **http://localhost:8000/app/**. The app finds the API on the same address automatically.

1. **Caregiver:** choose *Caregiver*, create an account (or sign in), add the patient.
2. **Patient device:** in the caregiver app open *Devices → Pair a device* to get a code. On the patient's browser open the
   same address, choose *Patient* and enter the code. To try both roles on one computer, use separate browser storage —
   e.g. caregiver at `http://localhost:8000/app/` and patient at `http://127.0.0.1:8000/app/`, or two browser profiles.
3. Allow the **microphone** when asked (needed for *Talk to AUNiM*) and keep the patient tab open.

**Browser limits** (the caregiver's *Devices* page flags these):
- Reminders ring only while the AUNiM tab is open; for a bedside tablet keep the tab open and the screen awake. The phone
  apps (Android/iOS) ring even when closed.
- Browsers allow the microphone only on `https://` or `localhost`. Opening `http://<this-computer's-IP>:8000/app/` from a
  phone on your Wi-Fi shows the app, but *Talk* will not get the microphone — use HTTPS (below).
- English and Thanglish replies use the browser's own voice; Tamil uses IndicF5 audio from the server.
- After rebuilding the web app, a normal reload picks up the new version (the server tells browsers to revalidate).

### Other devices on your network (HTTPS)

Put any HTTPS reverse proxy in front of port 8000. With [Caddy](https://caddyserver.com) on the same Mac:

```bash
brew install caddy
caddy reverse-proxy --from <your-mac-name>.local --to localhost:8000   # local HTTPS certificate, trust it once
```

Then open `https://<your-mac-name>.local/app/` on the phone or tablet. Tailscale (`tailscale serve 8000`) also works and
gives a trusted certificate without installing anything on the phones.

### Hosting on a server

Run the same pieces on one machine (a GPU is strongly recommended for IndicF5), with a domain and HTTPS in front:

```bash
cd apps/aunim_app && flutter build web --release --base-href /app/

cd backend
export AUNIM_ENV=production
export AUNIM_SECRET_KEY="$(python3 -c 'import secrets; print(secrets.token_urlsafe(48))')"   # keep it; changing it signs everyone out
export AUNIM_DATABASE_URL="postgresql+psycopg://aunim:<password>@localhost:5432/aunim"     # SQLite is fine for one family
export AUNIM_PUBLIC_BASE_URL="https://care.example.com"
.venv/bin/uvicorn aunim.main:app --host 127.0.0.1 --port 8000 --proxy-headers
```

```text
# Caddyfile — automatic HTTPS from Let's Encrypt
care.example.com {
    reverse_proxy 127.0.0.1:8000
}
```

- Database migrations run automatically at startup.
- Keep the model services (8081–8083) bound to `127.0.0.1`. Browsers only ever talk to the backend (INV-12).
- Back up `backend/data/` (SQLite database, media, cached voice audio) or the Postgres database and `data/media`.
- All settings can go in `backend/.env` instead of `export` (same `AUNIM_` names; see `backend/aunim/core/config.py`).

**Troubleshooting:** a blank page usually means the web app wasn't built (step 4) — the backend then serves only the API.
"Server took too long" on *Talk* means a model service is down; *Settings → Companion AI* shows which one.

## Tests

```bash
cd backend && .venv/bin/python -m pytest      # 90 tests incl. one or more per safety invariant (INV-01..14)
cd apps/aunim_app && flutter analyze && flutter test
```

## Design notes
- Personal facts (schedule, medicines, meals, people) are composed from records; the LLM only rephrases (accepted only if names/numbers survive), narrates approved memories, and does small talk — every output passes language, grounding, safety and impersonation validators, else a curated ta/en/Thanglish fallback.
- Reminders are scheduled with the OS from a persisted on-device SQLite window (fire with the app closed on Android/iOS; browsers ring only while open — flagged in the caregiver's reminder-health panel).
- SOS shows "delivered" only after a caregiver's app posts a receipt.
