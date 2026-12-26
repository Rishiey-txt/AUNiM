# AUNiM — An AI Companion for Brighter Days

AUNiM is a voice companion and daily-care app for people living with dementia: one Flutter app (Android, iOS, web,
macOS, Windows, Linux) with a **patient mode** and a **caregiver mode**, backed by FastAPI. Spec: [context.md](context.md).

Built for Sarvam AI's [Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon) in the
**Call Family More** resolution track (the app's whole purpose is keeping a patient with dementia in daily, spoken
contact with their family).

## Built with Sarvam

Every piece of speech and chat in AUNiM goes through the Sarvam API — there is no self-hosted or local-only model:

| Sarvam product | Used for |
|---|---|
| **Sarvam 105B** (`sarvam-105b-conversations`) | The companion's open-ended replies: small talk, narrating an approved memory, rephrasing a fact already looked up from the patient's own records. |
| **Saaras v4** | Speech-to-text for the patient's spoken turns, in Tamil, English and Thanglish (code-mixed Tamil/English), including Saaras's codemix mode. |
| **Bulbul v4 Flash** | Text-to-speech for the companion's spoken replies, in the patient's own chosen language. |

Conversation languages include Bengali, Gujarati, Hindi, Kannada, Malayalam, Marathi, Odia, Punjabi, Tamil, Telugu, English and Thanglish. Interface localization currently covers Tamil and English. Language selection is available in patient conversation and settings.

Set `AUNIM_SARVAM_API_KEY` on the backend. Never put the key in the Flutter app. For the live demo, open [AUNiM on Render](https://aunim-demo.onrender.com/app/). The free instance may take time to wake and its SQLite data and media are ephemeral across restarts. Use fictional data only.

A physical Android phone needs a backend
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
- Tamil-script reply segments use Sarvam Bulbul v4 Flash. English and Latin Thanglish segments use device speech.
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


## Conversation memory and reviewed translation

In caregiver Settings, enable Conversation memory for the selected patient. Summaries are AI drafts retained for seven days, visible to authorized caregivers. Clear removes them immediately. Turning memory off also clears them. The hourly worker removes expired rows, and every lookup excludes expired rows immediately.

To demonstrate recall, create and discuss a verified family story, wait for its summary to appear in Settings, start a new patient conversation, and ask “Continue yesterday’s story.” The companion reopens an unambiguous approved memory referenced by a recent summary. Questions with multiple possible stories or no usable reference ask for context. General conversational summaries are available for caregiver review. Automated recall uses approved memory links and recognized general conversation topics. Unsupported or ambiguous topics prompt for context.

In Memory vault, choose Draft Tamil translation or Draft English translation. Review the original and editable result in AI drafts. Approval replaces the story with the reviewed translation and retains the original in the draft. A changed source requires a fresh translation.

| Product | Working feature | Code |
| --- | --- | --- |
| Saaras v4 | Patient speech transcription | `backend/aunim/ai_gateway/adapters/speech.py` |
| Sarvam 105B | Companion replies and opt-in summary drafts | `backend/aunim/conversation/memory.py` |
| Bulbul v4 Flash | Tamil-script speech output | `backend/aunim/ai_gateway/pipeline.py` |
| Mayura | Reviewed story translation | `backend/aunim/memories/router.py` |

## Demo video

[Watch the Pixel 7 demo](docs/demo/aunim-hackathon.mp4)

- 0:00 Caregiver reviews and approves a live Mayura translation.
- 0:30 Tamil recall from a prepared prior session.
- 0:48 Thanglish recall with a Latin-script response.
- 1:06 Family contact confirmation and dialer handoff.

The recording uses fictional data and a separate debug test build to submit prepared text prompts. The release build does not include the test controls. Sarvam responses and translation were live. English narration was synthesized for the recording. The dialer opened, but no call was connected. Microphone recognition of synthetic speaker audio was unreliable in the initial test.


## Email verification

Email verification is available when SMTP is configured. Set these backend environment variables in your hosting dashboard.

- `AUNIM_EMAIL_VERIFICATION_REQUIRED=true`
- `AUNIM_PUBLIC_BASE_URL` to the public HTTPS origin, for example `https://aunim-demo.onrender.com`
- `AUNIM_SMTP_HOST`, `AUNIM_SMTP_PORT` (default 587), `AUNIM_SMTP_FROM`
- `AUNIM_SMTP_USERNAME` and `AUNIM_SMTP_PASSWORD` if your SMTP server requires authentication
- `AUNIM_SMTP_SSL=true` for implicit TLS, typically port 465. Port 587 uses STARTTLS by default.

Keep SMTP credentials in the host's secret environment settings. Enable verification only after configuring the sender. The default is disabled for local development. When enabled, existing unverified caregivers must verify before signing in. Links expire after 30 minutes, are single-use, and require setting a password on the verification page. Resend is rate limited. Verify delivery with a real mailbox before relying on the flow.
