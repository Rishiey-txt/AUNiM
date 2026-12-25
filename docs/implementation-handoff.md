# AUNiM implementation handoff

## Goal and decisions

The user approved the [patient experience and Sarvam plan](https://chatgpt.com/space/page_737b2e92940c819185f5e2a37d0a3cf7). AUNiM should help an older person living with dementia hear today's next activity, reach a familiar person, and listen to a family photo without having to read or navigate complex menus. Sarvam is the preferred speech provider, with open-weight services on a configurable host as fallback. The product is general purpose across host machines. Android is the first rollout. The team will do the initial walkthrough. The user also asked for an adaptive, legible color theme and recently said the UI and logo looked bad.

## Current working tree

All changes are uncommitted. Do not discard the working tree. `git diff --check` passed at handoff. The local `backend/.env` exists, is ignored by Git, and contains a configured Sarvam API key. Never print or commit that key. The user posted a key in chat earlier and was advised to rotate it. Check with the user if rotation status matters.

Backend changes in `backend/aunim/ai_gateway/adapters/speech.py`, `core/config.py`, `conversation/router.py`, and `ai_gateway/pipeline.py` add Saaras v4 STT and Bulbul v4 Flash TTS, preferred cloud speech with local fallback, server-side key configuration, model status labels, and removal of the stale conversation answer cache. `backend/tests/test_sarvam_speech.py` checks the cloud path, local-only mode, and STT fallback. Direct live Sarvam requests using synthetic Tamil succeeded. Bulbul returned audio and Saaras transcribed “வணக்கம்.” The full backend suite passed with 91 tests after those changes.

Flutter changes use the patient's chosen Tamil/Thanglish locale, show a retry cue after empty capture, leave SOS visible during Talk, reduce Home tiles, provide a confirmed quick contact call, and play a caregiver-approved photo description when there is no narration. Patient theme preferences now include system, light, and dark modes. `flutter analyze` passed before the most recent landing and logo edits. The latest APK was built and installed on the Pixel 7 **before** those edits, so it needs rebuilding and reinstalling.

## Phone and design state

A Pixel 7 is connected and authorized via USB. Its ADB serial is `2A171FDH20084W`. ADB is at `/Users/rishi/Library/Android/sdk/platform-tools/adb`. `adb install -r apps/aunim_app/build/app/outputs/flutter-apk/app-release.apk` succeeded. The app launched to the landing screen. This was a fresh install on this phone, since `pm list packages` showed no AUNiM package before installation. The backend was not running at the last check, so pairing and patient tasks were not tested.

The user criticized the landing UI and logo after seeing the phone. The previous screenshot showed a large cartoon scene, weak contrast in the headline and paragraph, and a default Flutter Android launcher icon. The latest unverified edits replace the in-app face logo with a teal voice signal mark, remove the cartoon landing illustration, shorten the landing copy, set explicit dark text, and simplify the opening layout. An original launcher icon was generated with ImageGen and resized into Android mipmap and web icon assets. Source image: `/Users/rishi/.codex/generated_images/01a2ad2f-fb66-76d0-887f-fab6eb8e351d/exec-734f994c-d3a9-4b1e-8aef-3853f9edf82a.png`. The old landing `_HeroArt` and `_HeroPainter` were removed from `landing_page.dart`. These latest edits have **not** been analyzed, built, installed, or visually reviewed. The icon assets may need a closer look at launcher size.

## Next actions

### Latest verification checkpoint

After this handoff was first written, `flutter analyze` passed with no issues for the new landing screen and logo. `git diff --check` also passed, and the Pixel 7 remained connected and authorized over USB. A fresh release APK built successfully and `adb install -r` returned `Success`, replacing the earlier install without clearing app data. The subsequent screenshot captured the phone lock screen, so the new landing UI and launcher icon are still visually unverified. Ask the user to unlock the Pixel 7, then relaunch the app and take fresh screenshots. The latest landing build is now installed on the phone.

1. Run `flutter analyze` in `apps/aunim_app` and fix any issues from the landing/logo edit. Run the focused backend test if backend code changes again.
2. Build a new release APK, install it on the connected Pixel 7 with `adb install -r`, launch it, and inspect screenshots of the landing and launcher. Check text contrast, clipping, icon quality, and theme appearance. Preserve existing app data.
3. Start the backend from `backend` and configure a phone-reachable server address. The app's emulator default `10.0.2.2:8000` does not work on a physical phone. With USB, ADB reverse on port 8000 plus the phone app's server setting `http://127.0.0.1:8000` is one option. A LAN or hosted backend is another. Do not expose secrets or real patient data.
4. Use the fictional fixture in `shared/fixtures/kamala.json` to pair and test the three patient tasks on the phone. Record behavior under Sarvam, local fallback, and backend disconnection. Verify a release upgrade preserves pairing after a paired baseline is established.
5. Continue the approved plan. Higher contrast caregiver theme control, complete cloud/local behavior across open-ended conversation, portable deployment, measured latency and API use, and real device failure behavior remain incomplete. The user asked to maximize legitimate hackathon scoring through working Sarvam integration, a public repo, demo, updates, and detailed feedback. No hackathon submission or progress post has been sent.

The first priority is verifying the latest UI and icon on the connected phone, then fixing what the screenshots show. The user is handing this work to another agent.

## Walkthrough on 25 Dec 2026 (second agent)

The status above this section is older. The approved plan at the ChatGPT link could not be opened (sign-in wall), so work followed this file.

**Tested on the `Medium_Phone_API_36.1` emulator** (the Pixel 7 was in use), against a scratch database seeded with the fictional fixture, not `backend/data/`. The latest APK is installed on the Pixel 7 with `adb install -r`; it has not been looked at there.

**Changed:** landing fits short phones; in-app logo matches the launcher icon; Android adaptive icon and full-bleed maskable web icons; smaller Talk card and full-width Home tiles on narrow phones; memory buttons stacked; Thanglish call dialog; offline Talk shows its message; pairing hint no longer truncates. Thanglish replies containing Tamil script are now rejected (INV-04), and re-phrased Thanglish replies keep the Tamil voice.

**Measured** (one run each, Mac on the same machine as the backend):

| Path | Speech to text | Tamil speech, new sentence |
|---|---|---|
| Sarvam (Saaras v4, Bulbul v4 Flash) | 0.4 s | 0.5 to 0.9 s |
| Sarvam unreachable, local fallback | 1.6 s | 8 to 17 s |

API use: one speech-to-text request per spoken Tamil or Thanglish turn, one text-to-speech request per uncached Tamil run.

**Findings not fixed**
- Pairing opens Android's "Alarms & reminders" settings page with no explanation, then asks for the microphone.
- With the local LLM, "enakku thotathai pathi pesanum" (let's talk about the garden) was classed as a help request. It only asks a confirmation question.
- The memory title sits below the fold under a photo on short phones.
- Photo descriptions are read with the device voice, not Sarvam.

**Not verified:** anything on the Pixel 7; microphone capture and audible playback; reminders firing; SOS; the web build.

**Still open from the plan:** caregiver theme control (needs the plan's wording), open-ended chat through a cloud model (sends patient text to a new use, so needs the owner's approval under context.md A5), portable deployment, real-device failure behaviour, hackathon submission.


## Pixel 7 walkthrough, 25 Dec 2026 (partial: stopped by usage limit)

Release build on the physical Pixel 7, fictional data, Thanglish, dark mode.

Passed:
- Pairing; notification, alarm and microphone permissions granted.
- Home shows the next reminder; spoken orientation audio was fetched.
- Family tile -> confirm -> dialer opened (no call placed).
- Memories -> Garden roses photo opened; "talk about this" opened Talk with a reply.

Findings (not fixed):
- Talk about this: reply is in Tamil script with Thanglish selected
  (template in `backend/aunim/ai_gateway/fallbacks/__init__.py` near line 254).
- Dark mode contrast: selected chips (Photos, Thanglish) are white on cream;
  Patient/Caregiver card descriptions and the server icon on the welcome screen are faint.

Not tested: microphone input, audible playback (not confirmed by ear or `dumpsys audio`),
a reminder actually ringing (test routine "Drink water (test)" set for 21:20), SOS.

## UI redesign + English-only screens, 26 Dec 2026

Two requests actioned:

1. **Screen text is always English now.** `app.dart`'s `MaterialApp.locale` is fixed
   to `Locale('en')` instead of switching to the patient's spoken-language locale.
   The patient's language setting (`patientLocale`, "Companion language" in Settings)
   now only drives voice: Talk's recogniser/TTS language and reply script
   (`talk_page.dart`, `ai_gateway/*`). `app_en.arb` already held correct English
   strings ("Memories", "Today", "View all", "Call", "Cancel", etc.); only the
   locale-selection logic needed to change. ta.arb / ta_Latn.arb stay as data but are
   no longer used for on-screen text.
2. **Calm Teal redesign** (`#087F8C` / `#36A6A0` / `#F5F8F7` / `#FFFFFF`): replaced the
   warm orange/peach palette in `core/theme.dart` with Calm Teal (kept the same field
   names — `AppColors.orange`, `.orangeDeep`, `.peach`, `.cream`, etc. — so every
   screen that already referenced them repainted without per-file edits). Added
   `AppColors.darkTint`/`darkTintSoft` and `context.tintStrong`/`accentText` for
   dark-mode-aware highlighted chips/nav (fixes the dark-mode contrast finding from
   the 25 Dec walkthrough: selected Photos/Thanglish chips, welcome-screen text).
   `LiquidGlassSurface` (`core/widgets/liquid_glass.dart`) now uses a solid
   translucent fill + soft shadow instead of a gradient wash, per "no gradients."
   Added `FloatingNavBar`: a translucent rounded glass pill bottom nav, used by
   `PatientShell` in place of the old `NavigationBar`. Caregiver shell (a side-rail
   list, not a `NavigationBar`) was left as-is; it already repaints via the same
   `AppColors` tokens.

   **Bug caught and fixed before shipping:** the first `FloatingNavBar` had no fixed
   height, so Scaffold's loose `bottomNavigationBar` constraint let the glass pill
   stretch to fill most of the screen (confirmed on-device, screenshot `r1.png` in
   the scratch folder). Fixed with an explicit `SizedBox(height: 78)` around the
   row content; rebuilt, reinstalled and re-screenshotted (`r2.png`–`r5.png`) to
   confirm Home, Memories and Settings all render correctly sized, in English, with
   readable dark-mode chips.

   `flutter analyze` and `flutter test` (4 tests) both pass after these changes.
   Not re-verified: caregiver screens on-device (dashboard, schedule, medication,
   memory vault) — only inspected for `AppColors` usage, not screenshotted.

## Pixel 7 reminder check (completes the 25 Dec walkthrough)

Scheduled a test routine a few minutes out via the caregiver API, backgrounded the
app (HOME, not force-stop), and confirmed with `dumpsys alarm` that Android had the
`ScheduledNotificationReceiver` alarm queued. At the scheduled time `dumpsys
notification` showed it fired: channel `aunim_reminders`, category `alarm`,
`HIGH_PRIORITY|AUTO_CANCEL`. Still not tested: microphone input, audible playback
(by ear), SOS.

## Third-party "design skills" from a YouTube video, 26 Dec 2026

User asked to install 7 Claude skills named in a video ("7 Claude Skills That Fix AI
Slop in UI Designs Forever"): frontend-design (skills.sh), Neobrutalism (skillsui.app,
free but email-gated), HTML Design Styles (skillmd.com), Terminal (skillsui.app,
**paid**, $12/mo), Minimalist (skills.sgomez.dev), Awwwards Web Design
(github.com/owenisas), 3D Web Experience (openskills.app). Declined to auto-install
any of them: they're unverified third-party packages/install scripts from unrelated
sites, one is a paid subscription — installing means downloading and running code
from an untrusted source. Told the user they can review and install these themselves.

Instead extended the already-approved Calm Teal redesign (closest in spirit to the
video's "Minimalist" skill: warm monochrome, no gradients, no heavy shadows) by giving
`AppCard` — the single shared card widget every screen in the app builds on — a soft
box-shadow instead of a flat bordered `Card`. Because every patient and caregiver
screen already composes `AppCard`, this one change gave the whole app soft-shadow
cards without touching each screen individually. Verified on the Pixel 7 in both dark
and light mode (device's light mode toggled temporarily with `adb shell cmd uimode
night no`, then restored). `flutter analyze` and `flutter test` (4 tests) pass.

## Palette swap: black + orange with gradients, 26 Dec 2026

User rejected the teal palette and asked for black and orange with gradients
(reversing the earlier "no gradients" direction). Swapped `AppColors` in
`core/theme.dart` again (same field names, so every screen repainted with no
per-file edits): `orange`→`#FF6A1A`, `orangeLight`→`#FFA24D`, `orangeDeep`→`#B33A00`,
backgrounds/cards to near-black in dark mode (`#0A0A0A`/`#1A1A1A`) and warm
off-white in light mode (`#F7F6F4`). `AppColors.gradient` is a real 3-stop diagonal
gradient again (was flattened to a solid during the teal pass), used by the mic
button, patient avatar and now `LiquidGlassSurface`'s glass wash. Verified on the
Pixel 7 (Home, Memories) in dark mode. `flutter analyze`, `flutter test` (4 tests)
and all 93 backend tests pass.

## Collapsed to a 4-colour palette, 26 Dec 2026

User said the app should use only 3-4 colours overall, not the full status-chip
rainbow (green/amber/blue/purple) layered on top of black/orange. Aliased
`AppColors.green/amber/blue/purple` (and their soft variants) onto `orange`/
`peachSoft` in `core/theme.dart` — same trick as the two earlier palette swaps:
one file, every screen's icon badges and status chips repaint automatically.
Kept `red`/`redSoft` as a genuinely distinct 4th colour, reserved only for
danger/SOS/alerts, since collapsing that into the accent would make the
emergency signal harder to tell apart from ordinary UI — a real safety concern
for this app, not just a style choice. Final set: black (ink/dark surfaces),
white/off-white (card/cream), orange (the one accent, incl. gradient), red
(danger only). Verified on the Pixel 7: Home's calendar/photos badges, which
were blue/green before, are now orange. `flutter analyze`, `flutter test`
(4 tests) and all 93 backend tests pass.

## Removed the local model fallback: Sarvam API only, 26 Dec 2026

User asked to drop the self-hosted model idea and use just the API connection.
Clarified first (AskUserQuestion) since Sarvam only covers speech (STT/TTS), not
chat — the LLM was always the local llama.cpp server (Tamil-LM-2B), and swapping
in any other chat API is a new third-party data processor per context.md A5. User
chose Sarvam's own chat model, Sarvam 105B (`sarvam-105b-conversations` — tuned for
real-time dialogue/voice agents, 32k context), keeping everything on the processor
already approved for speech.

Changes:
- `ai_gateway/adapters/speech.py`: removed `IndicConformerSTT`, `IndicF5TTS`,
  `PreferredSTT`/`PreferredTTS` (the fallback-to-local logic) entirely.
  `get_stt()`/`get_tts()` now return `SarvamSTT`/`SarvamTTS` directly; `healthy()`
  is just `bool(sarvam_api_key)`.
- `ai_gateway/adapters/llm_llamacpp.py` → renamed `llm.py`. `LlamaCppLLM` replaced
  by `SarvamLLM`, calling `POST https://api.sarvam.ai/v2/chat/completions` with
  the same `api-subscription-key` header the speech adapters already use. Kept
  the same `chat()` signature (`max_tokens`, `temperature`, `json_schema`, `stop`)
  so `pipeline.py`'s intent classification and rephrasing calls needed no changes;
  dropped `repeat_penalty`/`chat_template_kwargs`, which were llama.cpp-specific
  and aren't part of Sarvam's OpenAI-compatible request shape.
- `core/config.py`: removed `llm_base_url`, `stt_base_url`, `tts_base_url`,
  `model_timeout_seconds`, `speech_provider`/`local_only`. `llm_model_name`
  defaults to `sarvam-105b-conversations`.
- `conversation/router.py`: `/v1/conversation/status` no longer reports a
  cloud/local split; `tts_audio` no longer branches media type on a cache-key
  prefix (always `audio/wav` now, Sarvam-only).
- **Real test-isolation bug caught and fixed**: `tests/conftest.py` originally
  pointed the old local model URLs at a dead port so tests could never reach a
  real model. Swapping to a key-presence check (`bool(sarvam_api_key)`) meant a
  test that didn't explicitly stub settings could pick up the **real** Sarvam key
  from `backend/.env` (pydantic-settings' `env_file` is read regardless of
  `os.environ`, so `os.environ.pop(...)` wasn't enough — found this by writing a
  test for the "no key" case and watching it fail against the real key). Fixed by
  setting `AUNIM_SARVAM_API_KEY=""` explicitly in conftest (an explicit env var
  always outranks the `.env` file for the same setting), so no test can ever hit
  the real API, whatever is in `backend/.env`.
- `tests/test_sarvam_speech.py` rewritten for the Sarvam-only adapters (success,
  missing-key, and HTTP-failure cases); `backend/.env`'s now-unused
  `AUNIM_SPEECH_PROVIDER` line removed.
- CLAUDE.md updated: no more "model services" / `models/llm/run.sh` commands
  section, since there's nothing local left to start.

Deliberately **not** touched: the `models/` directory on disk (llama.cpp,
IndicConformer, IndicF5 scripts and run instructions) still exists — nothing in
the running app calls it anymore, but I didn't delete those files since the user
only asked to stop using the local-model approach in the app, not to remove the
scripts from the repo. Worth asking the owner whether to delete `models/` too, as
a separate cleanup.

Verified: `flutter analyze`/`flutter test` unaffected (Flutter side untouched by
this change); all 95 backend tests pass (2 new vs. the earlier 93); `ruff`/`mypy`
show only the same pre-existing errors as before, nothing new.

## API-key gate and launch-screen Tamil/English picker, 26 Dec 2026

Two requests, clarified first since both were architecturally significant
(where the API key lives; whether the picker affects on-screen text, which
reverses the "English-only screens" decision from earlier this session):
- Entering the API key on the app sets it on the backend (not stored on the
  phone), via a one-time setup screen.
- The launch-screen Tamil/English picker controls actual on-screen text, not
  just the voice language.

Backend — new `aunim/system/` module (model, service, router), migration
`a83a9edde36b`:
- `SystemConfig` singleton DB row holds the Sarvam key set from the app,
  taking priority over `AUNIM_SARVAM_API_KEY` in backend/.env (which still
  works unchanged for local dev). Loaded into a small process-wide cache
  (`system/runtime.py`) once at startup and on every successful write, so
  `speech.py`/`llm.py`'s per-call `healthy()`/`.transcribe()`/`.chat()` don't
  pay a DB round trip.
- `GET /v1/system/status` → `{"ai_configured": bool}`, no auth (the app needs
  it before anyone is signed in).
- `POST /v1/system/sarvam-key` → open on a fresh install (nothing to protect
  yet); once a key is already set, changing it needs a signed-in caregiver.
  This is a deliberate security trade-off for a single-household, not
  internet-facing deployment — flagged to the owner rather than decided
  silently.
- Test isolation: an autouse fixture resets the runtime cache before and
  after every test, the same bug class as the earlier Sarvam-key test leak.

App — new `/lang` (launch language picker, bilingual since no locale is
chosen yet) and `/connect` (API key entry) routes, both gating the router
ahead of the existing mode-based redirect. `uiLocale`/`aiConfigured` added to
`SessionState`, `aiConfigured` cached locally once confirmed so an
already-set-up device keeps working offline (patient mode is offline-first).
`MaterialApp.locale` now follows the chosen language instead of being forced
to English; "App language" toggles added to both patient and caregiver
Settings so the promise ("change this later in Settings") is real. ~10 new
ARB keys for the connect screen, in English and Tamil only (the UI toggle is
Tamil/English; Thanglish stays voice-only).

Verified on the Pixel 7 end-to-end: cleared app data, fresh install showed
the bilingual language picker, picking a language (by chance, a stray
automation tap landed on Tamil) correctly carried into the connect screen
rendering fully in Tamil, submitting a key against an unreachable server
address correctly showed a timeout error after the real 90s client timeout
(confirms the error path; didn't chase down why the pre-existing "Server
address" bottom sheet wouldn't take typed input from adb automation, since
that's pre-existing UI the server-address picker already shipped, not part
of this change). The reachable-backend success path (POST succeeds → app
proceeds past the gate) is covered by the backend's automated tests
(`tests/test_system_setup.py`, 5 tests) and direct code reading, not an
on-device tap-through.

flutter analyze: clean. flutter test: 4/4. Backend: 100/100 passing, ruff
clean on changed files.

## Full audit: errors and issues, 26 Dec 2026

Requested: "do a full audit on this application and fix the errors and issues."
Ran ruff, mypy and the full test suites on both sides, then read the on-device
findings still open from earlier walkthroughs, and fixed what was real.

**Backend — mypy now 0 errors (was 15), ruff clean except one file:**
- `activity/service.py`: a loop variable named `m` was reused for two
  different types in the same function (`Memory | None`, then `MealEntry`),
  which is why mypy flagged it — renamed the second loop's variable to
  `meal`. Two stale `# type: ignore` comments removed (`activity/service.py`,
  `worker/runner.py`) now that the underlying errors are gone.
- `sos/router.py`: `rows` had no annotation where a ternary mixed a query
  result with `[]`; annotated as `Sequence[SOSEvent]` and added `.all()`.
- `scheduling/router.py`: `_reconcile`/`_schedule_summary` took `owner: dict[str, str]`
  and spread it with `**owner` into `schedules_for(db, *, medication_id=...,
  routine_id=..., calendar_event_id=..., include_ended: bool = ...)` — mypy
  correctly flagged that a `dict[str, str]` can't satisfy a `bool` parameter.
  Added a `ScheduleOwner` `TypedDict` (the three string keys only, no
  `include_ended`) so the call is actually sound, not just silenced.
- `media/service.py`: `img` was reassigned across `Image.open` (returns
  `ImageFile.ImageFile`) → `ImageOps.exif_transpose` (returns `Image.Image |
  None`) → `.convert("RGB")`, which both narrowed the wrong way and dropped
  the `| None`. Split into `opened`/`transposed` with an explicit `assert
  transposed is not None` (exif_transpose only returns None when
  `in_place=True`, which this call never sets) — documents a real invariant
  instead of silently crashing on `.convert` if Pillow's behaviour changed.
- Ruff: fixed import-order/`Union`→`X | Y` nits in `alembic/env.py` and the
  new migration file; left `0001_initial_schema.py` as-is (an applied
  migration — CLAUDE.md says rewriting one needs the owner's sign-off, and
  this is cosmetic only).

**Real bug, not just a lint fix — Thanglish replies coming back in Tamil
script (open since the 25 Dec walkthrough):** `ai_gateway/language.py`'s
`detect_language()` classified any "Mixed"-script text (both Tamil and Latin
characters, each a non-trivial share) as `ta`. But Sarvam's codemix STT
engine legitimately produces mixed-script transcripts for genuine Thanglish
speech (confirmed on-device: `"Meena-வை அழை"`), and since `audio_turn` always
passes `input_language=None` (by design — it trusts what the patient actually
said over a possibly-stale client setting), that STT transcript's detected
language is what `reply_language_for` mirrors when `patient.reply_language`
is `"mirror"` (the default). So a patient speaking Thanglish, whose STT
happened to render part of it in Tamil script, got replies in pure Tamil
script even though "a mix of these" is explicitly permitted output under
INV-04. Fixed by returning `ta-Latn` for "Mixed", not `ta` — mixed script is
the signature of code-mixed Thanglish, not of occasional English loanwords in
Tamil (the ratio check in `script_of` already filters out the latter). Added
`test_codemix_stt_transcript_detected_as_thanglish_not_tamil` to
`test_thanglish_replies.py` as a regression test.

**App — two real on-device bugs fixed:**
- Pairing silently dropped the patient into Android's "Alarms & reminders"
  system settings screen with zero explanation (Android 12+ requires this for
  `requestExactAlarmsPermission()`; there's no in-app dialog for it). Added an
  `AlertDialog` shown right before the permission request, Android-only, with
  new `alarmPermissionTitle/Body/Button` strings in en/ta.
- `memory_view_page.dart`: the photo (`AspectRatio(4/3)`, width-driven) could
  grow taller than a short screen's viewport, pushing the memory's title
  below the fold without scrolling. Wrapped it in a
  `ConstrainedBox(maxHeight: screenHeight * 0.42)` so the title is always
  visible without scrolling, regardless of screen height.
- Re-verified the whole flow on the Pixel 7 after the previous session's two
  requests (English-only *screen text* vs. *UI follows the ta/en launch
  choice*) landed back to back: a full `pm clear` → language picker → Connect
  screen → successful key submission against a reachable test backend →
  landing page showed **`landing_page.dart`'s whole hero section (headline,
  body, both buttons, nav pills, revoked-device notice, the "What AUNiM
  does" sheet, and the server-address sheet) was still hardcoded English** —
  it predates this session's language work and was never touched by the
  "English-only" change (screens were already English, so nobody noticed),
  but it directly breaks the newer "UI follows ta/en" requirement. Added
  ~25 new ARB keys (en + ta) and wired them in; confirmed on-device that
  choosing தமிழ் now renders this entire first screen in Tamil.

flutter analyze: clean. flutter test: 4/4. Backend: 101/101 (added 1).
Test infra (backend process, adb reverse, app data) torn down afterward.
