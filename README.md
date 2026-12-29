# AUNiM — A voice companion for family connection

For a guided code tour, see the [architecture learning guide](docs/architecture-learning-guide.md), including system, database and sequence diagrams.

AUNiM helps people living with dementia revisit familiar stories, understand their daily plans and reach family members. Caregivers prepare and review the information the companion can use. The patient uses a simpler, voice-first interface on a paired device.

Built for Sarvam AI's [Year-End Hackathon](https://www.sarvam.ai/year-end-hackathon), **Call Family More** track. The project supports family contact through familiar names, reviewed memories and a confirmed call handoff.

## Try AUNiM

[Source repository](https://github.com/Rishiey-txt/AUNiM)

- [Live web app on Render](https://aunim-demo.onrender.com/app/) — the free instance may need time to wake. Its demo database and media are ephemeral.
- [Updated APK walkthrough](https://drive.google.com/file/d/1saZb6fApbHX0GMRiaV2c3dsGQomxdOmE/view?usp=drivesdk) — caregiver and patient dashboards in light mode. This walkthrough is silent.
- [Live Sarvam feature demo](docs/demo/aunim-hackathon.mp4) — translation review, Tamil and Thanglish recall, and family dialer handoff. Details and limitations below.

Use fictional data for demonstrations. AUNiM is a care-support prototype and does not provide diagnosis or replace professional care.

## The core experience

1. **Prepare** — a caregiver creates a patient profile, adds family contacts and approved stories, and sets routines and medication reminders.
2. **Pair** — generate a code under **Devices**, then enter it on the patient device.
3. **Talk** — the patient opens **Talk to AUNiM**, chooses a conversation language and speaks or types. AUNiM uses approved records for personal facts and asks for clarification when recall is ambiguous.
4. **Review** — a caregiver can review an editable translation before it replaces the story. Optional conversation summaries support later recall and can be cleared by the caregiver.
5. **Connect** — the patient chooses a family contact and confirms before the phone dialer opens. The operating system handles the call.

### Why this approach

A familiar name or story can provide a starting point for a family conversation. AUNiM combines a patient-facing companion with caregiver review and practical daily reminders. It keeps personal facts tied to stored records, with explicit uncertainty when a reference cannot be resolved. It does not claim clinical effectiveness.

## Sarvam in the core flow

| Product | Role | Implementation |
|---|---|---|
| **Saaras v4** | Transcribes patient speech, including code-mixed input | [Speech adapters](backend/aunim/ai_gateway/adapters/speech.py) |
| **Sarvam 105B** | Generates companion replies and opt-in summary drafts | [LLM adapter](backend/aunim/ai_gateway/adapters/llm.py), [memory](backend/aunim/conversation/memory.py) |
| **Bulbul v4 Flash** | Synthesizes spoken replies, with device speech as a fallback | [Speech adapters](backend/aunim/ai_gateway/adapters/speech.py), [pipeline](backend/aunim/ai_gateway/pipeline.py) |
| **Mayura / Sarvam Translate** | Drafts translations for caregiver review | [Memory routes](backend/aunim/memories/router.py), [pipeline](backend/aunim/ai_gateway/pipeline.py) |

The conversation selector supports Bengali, Gujarati, Hindi, Kannada, Malayalam, Marathi, Odia, Punjabi, Tamil, Telugu and English. Tamil and English speech can still contain mixed words. Interface localization covers Tamil and English. Supported language selection and code-mixed input are implemented; live quality across every language has not been independently validated.

### Architecture

```text
Patient Flutter app ── paired device API ── FastAPI ── Sarvam APIs
       │                                    │       Saaras / 105B / Bulbul / Mayura
       └─ local SQLite + OS reminders       └─ database + media + review controls
Caregiver Flutter / web app ── authenticated API ──┘
```

The backend holds the Sarvam key. Set `AUNIM_SARVAM_API_KEY` on the backend and never embed it in the app. The app uses the AUNiM API for speech and chat. Some responses use curated or device speech fallbacks when services are unavailable.

## Project score evidence

| Criterion | Evidence to inspect |
|---|---|
| Does it work? | Follow the paired caregiver-to-patient flow above. The demos show working screens and the live feature demonstration. |
| Sarvam depth | Speech recognition, dialogue, speech synthesis and reviewed translation are integrated in the main workflow. Product code links are listed above. |
| Usefulness | The Call Family More workflow connects familiar stories and contacts with daily care support. |
| Originality | Caregiver-reviewed personal context and multilingual recall are combined with a patient-friendly interface. |
| Polish | Separate role navigation, large patient touch targets, a consistent light theme, setup instructions and recorded demos are available. |

Sarvam lists five project questions worth up to 10 points each. The leaderboard contributes 10% of the final score and judges review the submission for the remaining 90%. See the [official FAQ](https://www.sarvam.ai/year-end-hackathon/faq) and [scoring page](https://www.sarvam.ai/year-end-hackathon#points).

## Run locally

From the repository root, install Python 3.12+ and Flutter, then run the following in separate terminal windows as needed.

```bash
# Install backend and test dependencies
cd backend
python3.12 -m venv .venv
.venv/bin/python -m pip install -e '.[dev]'
# Set AUNIM_SARVAM_API_KEY in the environment or backend/.env before starting.
.venv/bin/uvicorn aunim.main:app --host 0.0.0.0 --port 8000
```

The repository includes a web build under `backend/web`. To rebuild it after Flutter changes, run from the repository root.

```bash
(cd apps/aunim_app && flutter pub get && flutter build web --release --base-href /app/)
cp -R apps/aunim_app/build/web/. backend/web/
```

Open **http://localhost:8000/app/**. For Android, run `flutter run` from `apps/aunim_app` and configure a reachable backend address. The Android emulator uses `http://10.0.2.2:8000`.

Android builds need compileSdk 37 (AGP 9.5, Gradle 9.6 — already configured). iOS/macOS builds need full Xcode selected and its
license accepted once: `sudo xcode-select -s /Applications/Xcode.app && sudo xcodebuild -license accept`.

Fictional demo data: `cd backend && .venv/bin/python -m aunim.seed --email ... --password ...` (see `shared/fixtures/`).

## Use it in a browser

The backend serves the web app itself, so there is nothing else to host: rebuild it as described above if needed, start the backend,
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
(cd apps/aunim_app && flutter build web --release --base-href /app/)
cp -R apps/aunim_app/build/web/. backend/web/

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

The backend suite covers API behavior and safety invariants. Flutter tests cover app widgets and profile saving. Full-project analysis currently reports existing caregiver lint findings.

```bash
(cd backend && .venv/bin/python -m pytest)
(cd apps/aunim_app && flutter test)
(cd apps/aunim_app && flutter analyze)  # existing caregiver lint findings remain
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

## Demo recordings

[Updated light-mode walkthrough](https://drive.google.com/file/d/1saZb6fApbHX0GMRiaV2c3dsGQomxdOmE/view?usp=drivesdk) shows the caregiver dashboard, care-management pages, and patient home, memories and Today screens on a Pixel 7. It is silent and does not show a live conversation or connected call.

[Live Sarvam feature demo](docs/demo/aunim-hackathon.mp4) shows the following prepared fictional scenario.

- 0:00 Caregiver reviews and approves a live Mayura translation.
- 0:30 Tamil recall from a prepared prior session.
- 0:48 Thanglish recall with a Latin-script response.
- 1:06 Family contact confirmation and dialer handoff.

The feature recording used a separate debug test build to submit prepared text prompts. The release build does not include those test controls. Sarvam responses and translation were live. English narration was synthesized for the recording. The dialer opened, but no call was connected. Microphone recognition of synthetic speaker audio was unreliable in the initial test.

## Email verification

Email verification is available when SMTP is configured. Set these backend environment variables in your hosting dashboard.

- `AUNIM_EMAIL_VERIFICATION_REQUIRED=true`
- `AUNIM_PUBLIC_BASE_URL` to the public HTTPS origin, for example `https://aunim-demo.onrender.com`
- `AUNIM_SMTP_HOST`, `AUNIM_SMTP_PORT` (default 587), `AUNIM_SMTP_FROM`
- `AUNIM_SMTP_USERNAME` and `AUNIM_SMTP_PASSWORD` if your SMTP server requires authentication
- `AUNIM_SMTP_SSL=true` for implicit TLS, typically port 465. Port 587 uses STARTTLS by default.

Keep SMTP credentials in the host's secret environment settings. Enable verification only after configuring the sender. The default is disabled for local development. When enabled, existing unverified caregivers must verify before signing in. Links expire after 30 minutes, are single-use, and require setting a password on the verification page. Resend is rate limited. Verify delivery with a real mailbox before relying on the flow.
