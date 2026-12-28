# AUNiM architecture and learning guide

This guide explains the system as it exists in the repository. Start with the high-level view, then follow a voice turn and a reminder through the code. The diagrams use Mermaid, which GitHub renders directly.

## 1. What are we building?

AUNiM is a care-support prototype with two roles.

- A caregiver manages a patient's profile, family contacts, memories, medication schedules, routines and alerts.
- A paired patient device offers a simpler interface for conversation, reminders, memories, family contact and SOS.
- The backend stores authoritative records, checks permissions, coordinates AI requests and processes scheduled work.
- Sarvam APIs provide speech recognition, language-model responses, translation and speech synthesis.

AUNiM is not a clinician or an emergency service. Its outputs and delivery indicators have limits. Do not use real patient information in an unreviewed demo deployment.

## 2. High-level architecture

~~~mermaid
flowchart LR
    C[Caregiver Flutter app or web] -->|HTTPS + caregiver token| API[FastAPI backend]
    P[Patient Flutter app] -->|HTTPS + device token| API
    P <--> L[(Local SQLite)]
    P --> OS[OS notifications and audio]
    API <--> DB[(Server SQL database)]
    API <--> FS[Server media files]
    API <--> S[Sarvam APIs]
    W[Background worker thread] <--> DB
    W -. same backend process .-> API
~~~

The Flutter app runs in either caregiver or patient mode. The caregiver generally reads and writes through the API. The patient keeps a synchronized local copy of selected records so the interface and scheduled reminders can work without a continuous connection.

The server is a modular monolith. Most functionality runs in one Python application with separate modules. The worker currently runs in a thread in that process by default. The code also exposes a standalone worker entry point.

The default local database is SQLite. PostgreSQL support exists through SQLAlchemy and psycopg. The checked-in Render configuration uses SQLite and media under /tmp, which is ephemeral. Restarts or redeployments can erase those files. A persistent database and media store are required for dependable public use.

## 3. Technology stack and why

| Layer | Technology | Why it is used |
|---|---|---|
| Client | Flutter and Dart | One UI codebase for Android, iOS, web and desktop, with platform-specific integrations where needed. |
| State | Riverpod | Exposes session and API data to widgets and lets screens refresh when state changes. |
| Navigation | go_router | Routes users to onboarding, caregiver pages and paired patient pages. |
| HTTP | Dart http and Python httpx | Client-to-backend requests and backend-to-Sarvam requests. |
| Device database | Drift with SQLite | Stores a local patient snapshot, occurrences and an event outbox for offline use. |
| Device storage | flutter_secure_storage, shared_preferences | Secure storage for credentials and preferences for non-secret settings. |
| Audio | record, speech_to_text, audioplayers, flutter_tts | Capture microphone audio, optionally recognize speech on-device, play audio and provide device speech fallback. |
| Device services | flutter_local_notifications, timezone, permission_handler, connectivity_plus | Schedule local notifications, handle time zones and permissions, and react to connectivity changes. |
| Backend | FastAPI, Uvicorn, Python 3.12+ | HTTP routing, validation, dependency injection and an ASGI server. |
| Validation | Pydantic and pydantic-settings | Validate request bodies and load configuration from environment variables or .env. |
| Persistence | SQLAlchemy, Alembic, SQLite or PostgreSQL | Map Python objects to SQL tables and version schema changes. |
| Authentication | Argon2, PyJWT, opaque tokens | Hash passwords, sign short-lived caregiver access tokens and authenticate paired devices. |
| Media | Pillow, FFmpeg and ffprobe | Resize photos, strip metadata, process audio and video, and inspect durations. FFmpeg tools must be installed on the host for media processing. |
| AI | Sarvam 105B, Saaras, Bulbul, Mayura | Dialogue and summaries, speech recognition, speech synthesis and translation. |
| Testing | pytest, Hypothesis, Flutter test | Exercise backend invariants and app behavior. |
| Hosting | Render configuration | Runs the backend and serves the bundled web build. The configuration is for a free demo instance. |

The dependency declarations live in [pubspec.yaml](../apps/aunim_app/pubspec.yaml) and [pyproject.toml](../backend/pyproject.toml). The repository also contains a models directory from earlier experiments. The current AI gateway uses Sarvam APIs; it does not require a locally hosted model.

## 4. Low-level architecture

~~~mermaid
flowchart TB
    subgraph Flutter
      UI[Caregiver and patient screens]
      R[Riverpod session and providers]
      HTTP[Api singleton]
      DS[DeviceService]
      DB[(LocalDb / Drift SQLite)]
      AUDIO[AudioService and VAD]
      NOTIF[OS notifications]
      UI --> R
      UI --> HTTP
      UI --> AUDIO
      R --> HTTP
      DS <--> DB
      DS --> HTTP
      DS --> NOTIF
      AUDIO --> HTTP
    end
    subgraph FastAPI
      ROUTES[Feature routers]
      AUTH[Actor resolution and authorization]
      DOMAIN[Domain services]
      PIPE[AI conversation pipeline]
      ADAPT[Sarvam adapters]
      JOB[Job runner]
      ROUTES --> AUTH
      ROUTES --> DOMAIN
      AUTH --> SQL
      DOMAIN --> SQL[SQLAlchemy sessions]
      ROUTES --> PIPE
      PIPE --> DOMAIN
      PIPE --> ADAPT
      JOB --> SQL
    end
    HTTP --> ROUTES
    SQL <--> SERVERDB[(Server database)]
    ADAPT <--> SARVAM[Sarvam API]
    DOMAIN <--> MEDIA[Media directory]
~~~

### Client responsibilities

- [main.dart](../apps/aunim_app/lib/main.dart) starts Flutter and initializes app services.
- [app.dart](../apps/aunim_app/lib/app.dart) defines routes and redirects based on session mode. Routes beginning with /c/ are caregiver screens and /p/ are patient screens.
- [session.dart](../apps/aunim_app/lib/core/session.dart) restores the current role, selected patient, language and appearance.
- [api.dart](../apps/aunim_app/lib/core/api.dart) sends HTTP requests, attaches the appropriate token and handles errors. Caregiver token refresh is handled here.
- [config.dart](../apps/aunim_app/lib/core/config.dart) chooses the backend address. Web builds served under /app use their own origin. An Android emulator defaults to 10.0.2.2:8000. A physical phone needs a reachable server address.
- [DeviceService](../apps/aunim_app/lib/services/device_service.dart) synchronizes the paired device, schedules notifications, queues events and checks reminders.
- [LocalDb](../apps/aunim_app/lib/core/local_db.dart) provides local tables for key/value settings, entities, occurrences, the outbox and SOS records.
- [AudioService](../apps/aunim_app/lib/services/audio.dart) captures and plays audio. [VoiceActivityDetector](../apps/aunim_app/lib/services/voice_activity_detector.dart) detects sustained sound followed by silence using recorder amplitude samples.

### Backend responsibilities

- [main.py](../backend/aunim/main.py) creates the FastAPI app, mounts routers and the optional web build, runs migrations at startup and starts the in-process worker when enabled.
- [core/config.py](../backend/aunim/core/config.py) holds environment-based settings.
- [core/db.py](../backend/aunim/core/db.py) creates the SQLAlchemy engine and request-scoped database sessions.
- [core/authz.py](../backend/aunim/core/authz.py) resolves caregiver or device actors and checks access to a patient.
- Feature modules generally have models for SQL tables, routers for HTTP endpoints and services for business logic. Look under auth, patients, family, memories, media, scheduling, devices, sync, sos, notifications, activity and conversation.
- [AI pipeline](../backend/aunim/ai_gateway/pipeline.py) interprets a turn, retrieves allowed facts, generates or composes a response, validates it and prepares speech segments.
- [Worker](../backend/aunim/worker/runner.py) claims database jobs, runs handlers and retries failures. It can be run separately with python -m aunim.worker.runner.

### Data ownership

The server owns caregiver-managed records. The device owns evidence about local actions, such as a reminder being acknowledged. It uploads those events and the server reduces them into a status. Acknowledging a medication reminder does not prove the medication was taken.

~~~mermaid
flowchart LR
    CG[Caregiver edits] --> S[Server records]
    S -->|sync pull| D[Device snapshot]
    D -->|local action| O[Device outbox]
    O -->|sync push| E[Server event records]
    E --> R[Status reducer]
    R --> S
~~~

## 5. Sequence diagram — sign in and pair a patient device

~~~mermaid
sequenceDiagram
    actor C as Caregiver
    participant UI as Caregiver app
    participant API as FastAPI
    participant DB as Server DB
    participant P as Patient app
    C->>UI: Sign in
    UI->>API: POST /v1/auth/login
    API->>DB: Find user and verify password
    API-->>UI: Access token, refresh token, caregiver
    C->>UI: Generate pairing code for patient
    UI->>API: POST /v1/patients/{id}/devices/pairing-codes
    API->>DB: Check permission and store expiring code hash
    API-->>UI: Pairing code
    C->>P: Enter code
    P->>API: POST /v1/devices/pair
    API->>DB: Validate code and create device credential
    API-->>P: Device token and patient ID
    P->>API: GET /v1/sync/pull
    API-->>P: Patient snapshot and occurrence window
    P->>P: Save locally and schedule notifications
~~~

A caregiver token identifies a user and caregiver profile. A device token identifies one paired device and its patient. The backend checks permissions on the server. A caregiver can have admin, editor or viewer access. A device cannot use its token to edit caregiver-managed records.

Registration can require email verification, depending on configuration. Verification requires a functioning SMTP sender and a correct public base URL. Passwords are hashed with Argon2. Access tokens are signed JWTs, and refresh and device credentials are stored as hashes on the server.

Read [auth service](../backend/aunim/auth/service.py), [security helpers](../backend/aunim/core/security.py), [authorization](../backend/aunim/core/authz.py) and [device routes](../backend/aunim/devices/router.py).

## 6. Sequence diagram — voice conversation

~~~mermaid
sequenceDiagram
    actor P as Patient
    participant UI as Talk page
    participant A as AudioService and VAD
    participant API as FastAPI
    participant S as Sarvam
    participant DB as Server DB
    P->>UI: Tap microphone
    UI->>A: Start recording
    P->>A: Speak, then pause
    A-->>UI: Recording ends after silence
    UI->>API: POST /v1/conversation/turns/audio
    API->>S: Saaras transcription
    S-->>API: Transcript
    API->>DB: Read authorized patient context
    API->>S: Classify or generate when needed
    S-->>API: Candidate response
    API->>API: Validate and compose reply
    API->>S: Bulbul synthesis when available
    S-->>API: Audio
    API-->>UI: Text and audio segment references
    UI->>A: Play reply segments
    A->>API: Fetch signed audio URL
    API-->>A: Audio bytes
    A-->>P: Spoken reply
~~~

This is the main online path when server speech recognition is available. The app can also submit text to /v1/conversation/turns and use platform recognition as a fallback. Some turns are composed from records without an LLM call. Speech synthesis can fall back to device TTS when Sarvam is unavailable or exceeds its time budget.

The VAD uses amplitude, not a neural speech classifier. It requires sustained sound and ends a turn after roughly 1.2 seconds of quiet. Initial silence and maximum recording duration have timeouts. Background noise and quiet speech can affect detection. The patient starts each turn with the microphone button.

### What happens inside the AI pipeline?

~~~mermaid
flowchart TD
    T[Transcript or typed text] --> L[Language selection or detection]
    L --> I[Rule-based intent classification]
    I --> Q{Intent resolved?}
    Q -->|No| M[Sarvam LLM intent when available]
    Q -->|Yes| C[Read approved context]
    M --> C
    C --> R[Compose facts or generate conversational reply]
    R --> V[Grounding, language and safety validation]
    V -->|Accepted| F[Final reply]
    V -->|Rejected| B[Retry or curated fallback]
    B --> F
    F --> TTS[Speech segments]
~~~

For questions about a medication, family member or schedule, the backend reads stored records. The model is constrained when rephrasing personal facts. The pipeline contains intent rules, context packs, validators and fallbacks. Validation reduces risk but cannot guarantee clinical safety.

The server keeps short-lived conversation state in process memory. It can optionally store caregiver-controlled summaries for seven days. A summary can help resolve an approved memory reference in a later conversation. The summary is an AI draft and should not be treated as an independently verified fact. Clearing or disabling memory removes stored summaries.

Read [talk page](../apps/aunim_app/lib/features/patient/talk_page.dart), [conversation routes](../backend/aunim/conversation/router.py), [pipeline](../backend/aunim/ai_gateway/pipeline.py), [speech adapter](../backend/aunim/ai_gateway/adapters/speech.py), [LLM adapter](../backend/aunim/ai_gateway/adapters/llm.py) and [conversation memory](../backend/aunim/conversation/memory.py).

## 7. Sequence diagram — scheduling and offline reminders

~~~mermaid
sequenceDiagram
    actor C as Caregiver
    participant API as FastAPI
    participant DB as Server DB
    participant W as Worker
    participant P as Patient app
    participant OS as OS scheduler
    C->>API: Save routine or medication schedule
    API->>DB: Store schedule and generate occurrences
    W->>DB: Extend horizon and check follow-ups
    P->>API: Pull updated occurrence window
    API-->>P: Upcoming occurrences
    P->>P: Persist local snapshot
    P->>OS: Schedule local notifications
    Note over P,OS: Device may be offline
    OS-->>P: Reminder becomes due
    P->>P: Record acknowledgement or report in outbox
    P->>API: POST /v1/sync/events when online
    API->>DB: Deduplicate event and reduce status
    API-->>P: Per-event results and updated occurrences
~~~

A schedule is a definition of recurrence. An occurrence is one scheduled instance. The generator expands local wall-clock times and recurrence rules into UTC instants. The reducer applies device and server events to determine status.

The worker extends the scheduling horizon, checks missing responses, escalates configured cases, creates weekly reports and cleans expired summaries. Jobs are stored in SQL and claimed with locking or conditional updates. The current Render setup runs the worker in the web process, so a sleeping or stopped service cannot process jobs until it runs again.

The patient app schedules OS notifications from its local window. Platform permissions, battery settings and OS restrictions can affect delivery. The browser has additional limitations and must remain open for reminders. Caregiver device-health screens expose some of these limitations.

Read [schedule generator](../backend/aunim/scheduling/generator.py), [schedule service](../backend/aunim/scheduling/service.py), [status reducer](../backend/aunim/scheduling/reducer.py) and [sync routes](../backend/aunim/sync/router.py).

## 8. Sequence diagram — SOS and delivery

~~~mermaid
sequenceDiagram
    actor P as Patient
    participant D as Patient device
    participant API as FastAPI
    participant DB as Server DB
    participant C as Caregiver app
    P->>D: Confirm SOS
    D->>D: Store priority event and attempt upload
    D->>API: Submit SOS
    API->>DB: Record SOS and create notification
    C->>API: Poll inbox
    API-->>C: Alert
    C->>C: Surface alert locally
    C->>API: Post delivery receipt
    API->>DB: Mark delivered
    D->>API: Check status
    API-->>D: Confirmed status
~~~

The caregiver inbox polls while the app is running. The backend counts delivery after a receipt, and the device must not claim a confirmed delivery when it has none. Offline devices, stopped apps and network outages can prevent delivery. This is a prototype alert path and should not be relied on as an emergency dispatch system.

Read [SOS service](../backend/aunim/sos/service.py), [notification service](../backend/aunim/notifications/service.py) and [caregiver inbox](../apps/aunim_app/lib/services/caregiver_inbox.dart).

## 9. Database and storage

The server database holds users, caregiver links, patients, devices, family members, schedules, occurrences, events, memories, media metadata, conversation metadata, optional summaries, notifications, jobs and audit records. Media bytes live in a server directory, referenced by storage keys. Signed URLs allow time-limited access to media and generated audio.

The following is a conceptual relationship diagram, not a complete SQL schema.

~~~mermaid
erDiagram
    USER ||--|| CAREGIVER : has
    CAREGIVER ||--o{ CAREGIVER_PATIENT_LINK : participates
    PATIENT ||--o{ CAREGIVER_PATIENT_LINK : shared_with
    PATIENT ||--o{ DEVICE : pairs
    PATIENT ||--o{ FAMILY_MEMBER : has
    PATIENT ||--o{ MEMORY : has
    PATIENT ||--o{ SCHEDULE : has
    SCHEDULE ||--o{ OCCURRENCE : expands_to
    OCCURRENCE ||--o{ REMINDER_EVENT : records
    PATIENT ||--o{ CONVERSATION_SESSION : has
    CONVERSATION_SESSION ||--o{ CONVERSATION_TURN : records
~~~

SQLAlchemy models are in each backend module's models.py. Alembic revisions live under [backend/alembic/versions](../backend/alembic/versions). A migration changes schema; it does not back up data.

Patient-device SQLite is a separate database. It holds cached entities, local occurrence state and pending events. Synchronization uses a cursor and tombstones for changes, while the occurrence window is refreshed. Event IDs allow duplicate uploads to be recognized.

## 10. Media and translation

A caregiver uploads a photo, audio or video. The media service validates the declared type and size, processes files and removes metadata where supported. Photos are resized and thumbnails generated. Audio and video processing uses FFmpeg and ffprobe. Memory records reference media and can be made visible to the patient.

For translation, the caregiver requests a draft through the memory workflow. Mayura produces a candidate translation. The caregiver reviews and approves it before replacing the story. The original is retained in the draft, and a changed source requires a fresh translation.

Read [media service](../backend/aunim/media/service.py) and [memory routes](../backend/aunim/memories/router.py).

## 11. Deployment and configuration

~~~mermaid
flowchart LR
    GH[GitHub source] --> R[Render build and web service]
    R --> APP[Flutter web files in backend/web]
    R --> API[Uvicorn and FastAPI]
    API --> TEMP[(Temporary SQLite and media on Render)]
    API --> S[Sarvam APIs]
    API --> SMTP[SMTP server if configured]
    API --> W[Worker thread]
~~~

The checked-in [render.yaml](../render.yaml) installs the Python package and starts Uvicorn. The web build is bundled under backend/web. Render's default filesystem is ephemeral and /tmp is not persistent. The deployed environment may override the blueprint, so check the hosting dashboard for the actual settings.

Important environment variables include:

| Variable | Purpose |
|---|---|
| AUNIM_DATABASE_URL | SQLAlchemy connection URL. Use a persistent PostgreSQL URL for a shared deployment. |
| AUNIM_SECRET_KEY | Stable signing secret for JWTs and signed links. Keep private. |
| AUNIM_SARVAM_API_KEY | Backend-only Sarvam credential. Keep private. |
| AUNIM_MEDIA_DIR | Directory for uploaded media. It must be durable for real use. |
| AUNIM_PUBLIC_BASE_URL | Public origin used for links such as email verification. |
| AUNIM_EMAIL_VERIFICATION_REQUIRED | Enables the verification flow when SMTP is configured. |
| AUNIM_SMTP_HOST, AUNIM_SMTP_PORT, AUNIM_SMTP_FROM | Email server and sender configuration. |
| AUNIM_SMTP_USERNAME, AUNIM_SMTP_PASSWORD | SMTP credentials when required. |
| AUNIM_RUN_WORKER_IN_PROCESS | Controls the worker thread at app startup. |

Never commit .env files, API keys, database passwords or signing keys. The Flutter app should only know the AUNiM backend address. The server is responsible for calling Sarvam.

### Scaling considerations

The existing implementation has several constraints to address before onboarding real families.

- Move the database and media to durable storage and test restoration from backups.
- Move the worker to a separately managed process if availability or scale requires it. Avoid running duplicate in-process workers accidentally.
- Conversation state and login rate limiting are currently in process memory. Multiple API replicas need a shared state/rate-limit design or a different session strategy.
- The media directory and TTS cache are local files. Multiple replicas need shared storage or object storage and consistent signed access.
- The job runner has retry logic and database claims. Review crash recovery and idempotency under concurrent load before relying on it for critical notifications.
- Add operational monitoring, privacy controls, security testing and qualified clinical review. Review applicable legal obligations with qualified counsel.

## 12. Run and explore locally

From the repository root, create a Python environment and install the backend.

~~~bash
cd backend
python3.12 -m venv .venv
.venv/bin/python -m pip install -e '.[dev]'
# Configure AUNIM_SARVAM_API_KEY securely in the environment or backend/.env.
.venv/bin/uvicorn aunim.main:app --host 0.0.0.0 --port 8000
~~~

From the repository root in another terminal, run Flutter.

~~~bash
cd apps/aunim_app
flutter pub get
flutter run
~~~

Use a reachable backend address in the app. For an emulator, 10.0.2.2 points to the host. For a physical phone, use a reachable host address or HTTPS endpoint. Use fictional records only. The web app can be rebuilt with flutter build web --release --base-href /app/ and copied from apps/aunim_app/build/web into backend/web.

To run tests from the repository root:

~~~bash
(cd backend && .venv/bin/python -m pytest)
(cd apps/aunim_app && flutter test)
(cd apps/aunim_app && flutter analyze)
~~~

Backend tests use isolated databases and mocked AI behavior. Passing them does not establish live Sarvam quality or prove that an actual phone speaker is audible. Flutter analysis may report existing caregiver lint findings.

## 13. Suggested learning path

1. Open the caregiver dashboard and follow a request from [providers.dart](../apps/aunim_app/lib/features/caregiver/providers.dart) through Api to a backend router.
2. Read core/authz.py and explain why a device cannot edit another patient's records.
3. Trace a pairing code through devices/router.py and the first sync pull.
4. Create a fictional routine. Follow the schedule generator, local occurrence and event reducer.
5. Follow Talk to AUNiM through the recording, audio turn, pipeline and playback code.
6. Read conversation/memory.py and explain the opt-in, retention and clearing behavior.
7. Read worker/runner.py and identify the jobs that run periodically.
8. Run the tests and change a fictional test case to see which layer detects a failure.

### Practice questions

- Why does a patient device need a local database? It preserves a usable snapshot and pending actions during disconnection.
- Why is the server authoritative for personal facts? The AI should ground answers in caregiver-managed records.
- What happens if the same event is uploaded twice? The server uses the event ID to deduplicate it.
- Why can the demo lose an account? Its checked-in Render configuration stores SQLite in temporary storage.
- Why might a text reply appear without audio? Speech synthesis, signed audio retrieval or device playback can fail. The client has a device speech fallback.
- Does the current app use a hosted Sarvam Voice Agent? No. It orchestrates Sarvam model APIs directly in the backend.
- Does it use Neo4j, LangChain or a vector database? The current core flow uses SQLAlchemy, SQL queries and application-level memory retrieval. Those extra systems are not required for this implementation.

## 14. Glossary

- API — an interface through which the app requests data or actions.
- JWT — a signed token containing claims about a caregiver session.
- Actor — the authenticated caregiver or paired device making a request.
- VAD — voice activity detection, used here to end recording after a pause.
- STT — speech to text, handled by Saaras or a device recognizer.
- TTS — text to speech, handled by Bulbul or device speech.
- RRULE — a recurrence rule for repeating schedules.
- Outbox — a local queue of events waiting for upload.
- Idempotency — repeating an operation does not duplicate its effects.
- Migration — a versioned database schema change.
- Modular monolith — one deployable application organized into distinct feature modules.


## 15. Worked example: follow one text turn

Suppose a paired patient asks about a familiar person. The app first opens a conversation session, then can submit a text turn. The following example uses fictional values.

~~~json
{
  "session_id": "replace-with-open-session-id",
  "text": "Tell me about Karthik",
  "input_language": "en",
  "stt_engine": "text"
}
~~~

1. Flutter sends the request to POST /v1/conversation/turns with the device credential.
2. The FastAPI router validates the JSON using TextTurn. The current_device dependency identifies the paired device.
3. _run_turn loads the session and patient, then invokes the conversation pipeline. The pipeline interprets the request and retrieves relevant approved records. Ambiguous or missing information can lead to a clarification.
4. The backend saves a ConversationTurn and returns a response containing reply.text, language, segments, and metadata such as reply_source and cited_record_ids.
5. The app displays the reply and handles speech playback through the voice flow. Audio requests and playback have additional failure points.

Read [the router](../backend/aunim/conversation/router.py) alongside [the pipeline](../backend/aunim/ai_gateway/pipeline.py). Try changing the fictional name to one absent from the records. Observe the difference in the response and trace which branch produces it.

When debugging, first check whether the request reached the server and passed authentication. Next inspect the session and retrieval result, then the AI adapter response and finally client playback. Avoid logging real patient speech or credentials.
