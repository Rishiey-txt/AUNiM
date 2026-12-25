# AUNiM — An AI Companion for Brighter Days

AUNiM is a voice companion and daily-care app for people living with dementia: one Flutter app (Android, iOS, web,
macOS, Windows, Linux) with a **patient mode** and a **caregiver mode**, backed by FastAPI. Spec: [context.md](context.md).

Built for Sarvam AI's [Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon) — closest fit is the
**Call Family More** resolution track (the app's whole purpose is keeping a patient with dementia in daily, spoken
contact with their family), with the companion itself usable under **Open Initiative** too.

## Built with Sarvam

Every piece of speech and chat in AUNiM goes through the Sarvam API — there is no self-hosted or local-only model:

| Sarvam product | Used for |
|---|---|
| **Sarvam 105B** (`sarvam-105b-conversations`) | The companion's open-ended replies: small talk, narrating an approved memory, rephrasing a fact already looked up from the patient's own records. |
| **Saaras v4** | Speech-to-text for the patient's spoken turns, in Tamil, English and Thanglish (code-mixed Tamil/English), including Saaras's codemix mode. |
| **Bulbul v4 Flash** | Text-to-speech for the companion's spoken replies, in the patient's own chosen language. |

Languages: **Tamil (`ta`)**, **English (`en`)** and **Thanglish (`ta-Latn`)** — picked once by the patient and used for
both the on-screen UI and the voice conversation.

Set `AUNIM_SARVAM_API_KEY` in `backend/.env`, or set it from the app's own first-run setup screen, which stores it on
the backend instead. Put the key on the backend, never in the Flutter app. A physical Android phone needs a backend
address it can reach, since `10.0.2.2` works only in an emulator.

## Run it

```bash
# 1. Backend (http://localhost:8000; also serves the web app at /app/)
cd backend && .venv/bin/uvicorn aunim.main:app --host 0.0.0.0 --port 8000

# 2. Web build (rebuild after app changes)
cd apps/aunim_app && flutter build web --release --base-href /app/

# Phone/tablet: flutter run (Android emulator reaches the host at 10.0.2.2:8000)
```

Android builds need compileSdk 37 (AGP 9.5, Gradle 9.6 — already configured). iOS/macOS builds need full Xcode selected and its
license accepted once: `sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept`.

Fictional demo data: `cd backend && .venv/bin/python -m aunim.seed --email ... --password ...` (see `shared/fixtures/`).

## Use it in a browser

The backend serves the web app itself, so there is nothing else to host: build it once (step 2 above), start the backend,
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
- Replies are spoken with Sarvam's Bulbul v4 Flash audio from the server, in whichever of the three languages the patient chose.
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

Run the backend on one machine, with a domain and HTTPS in front:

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
- Clients only ever talk to the AUNiM backend, never Sarvam directly (INV-12).
- Back up `backend/data/` (SQLite database, media, cached voice audio) or the Postgres database and `data/media`.
- All settings can go in `backend/.env` instead of `export` (same `AUNIM_` names; see `backend/aunim/core/config.py`).

**Troubleshooting:** a blank page usually means the web app wasn't built (step 2 above) — the backend then serves
only the API. "Server took too long" on *Talk* usually means `AUNIM_SARVAM_API_KEY` isn't set yet — set it in
`backend/.env` or from the app's own first-run setup screen.

## Tests

```bash
cd backend && .venv/bin/python -m pytest      # 101 tests incl. one or more per safety invariant (INV-01..14)
cd apps/aunim_app && flutter analyze && flutter test
```

## Design notes
- Personal facts (schedule, medicines, meals, people) are composed from records; the LLM only rephrases (accepted only if names/numbers survive), narrates approved memories, and does small talk — every output passes language, grounding, safety and impersonation validators, else a curated ta/en/Thanglish fallback.
- Reminders are scheduled with the OS from a persisted on-device SQLite window (fire with the app closed on Android/iOS; browsers ring only while open — flagged in the caregiver's reminder-health panel).
- SOS shows "delivered" only after a caregiver's app posts a receipt.
