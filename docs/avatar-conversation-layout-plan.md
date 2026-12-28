# Patient avatar and conversation layout plan

## Goal

Keep the approved illustrated avatar visible throughout a conversation. Make mouth movement visibly follow actual speech. Hide previous messages from the main screen while retaining the existing conversation context.

This document is a plan. It does not change application behavior.

## Findings from the code

- TalkPage places the avatar and message bubbles in the same ListView. Automatic scrolling can move the avatar out of view.
- Up to six bubbles occupy the main view. Long responses compete with the avatar for space.
- Server audio drives the mouth only when valid timed cues or a supported PCM WAV envelope are available.
- Device speech does not currently drive the mouth notifier.
- The avatar has three visible mouth poses. Audio amplitude primarily blends the resting and open poses. It cannot identify phonemes.
- The user reports no visible lip synchronization. The active playback route and actual audio format must be measured on the phone before choosing the fix.

## Proposed alignment

Use a fixed vertical layout inside SafeArea.

1. A compact top bar contains Back and a conversation-history control.
2. A separate, centered avatar region occupies the largest share of available space. It never belongs to the transcript scroll view.
3. A short status label sits immediately below the avatar.
4. A bounded caption panel shows only the current assistant reply. Long text scrolls inside this panel. Older turns disappear from the main view.
5. A fixed lower control area contains the microphone/stop control, replay, typing and language selection. Preserve the existing emergency control and avoid overlap.

Illustrative arrangement:

~~~text
┌─────────────────────────────┐
│ Back                History │
│                             │
│         AVATAR              │
│    stays visible here       │
│                             │
│         Speaking…           │
│ ┌─────────────────────────┐ │
│ │ Current reply caption   │ │
│ │ scrolls within this box │ │
│ └─────────────────────────┘ │
│        Microphone           │
│   Replay · Type · Language  │
└─────────────────────────────┘
~~~

Use LayoutBuilder and actual available height, including the patient navigation and emergency controls. Start with roughly half the available content height for the avatar, then adjust around minimum touch targets and text scaling. Validate dimensions on the phone before finalizing them.

On short screens, reduce the caption panel and avatar proportionately while retaining both. Keep controls reachable. Open typing in a keyboard-aware sheet rather than moving the avatar behind the keyboard.

## Conversation visibility

- Keep previous turns out of the main voice screen.
- Show the current reply in the caption panel during playback and until the next turn.
- On a new turn, replace the caption with the current transcript or Thinking status, then the new reply.
- History opens a separate sheet with scrollable messages. Closing it restores the same avatar layout.
- Hiding messages changes presentation only. It does not clear backend session context, caregiver memory settings or retention rules.
- Avoid placing translucent historical messages behind the character. A hidden history panel gives a clearer view.
- Keep complete reply text available for accessibility and reading at the patient's own pace. Do not discard text after a timer.

## Lip-sync repair

### Diagnose on the physical phone

Record which output route is used for each reply, its codec/sample format, whether envelope decoding succeeds, and whether playback position updates arrive. Use non-sensitive diagnostic values and fictional text.

Check actual mouth notifier values and rendered mouth regions during audio playback. Verify that the generated open-mouth patch aligns correctly with the resting portrait.

### Connect motion to actual playback

- Model preparation, playing, completion, interruption and failure separately. The speaking state should follow playback start, rather than audio downloading.
- Use supported WAV amplitude windows when timed cues are absent.
- Support additional sample formats only when the observed Sarvam response requires them. Alternatively, normalize server speech audio to the supported PCM format.
- Smooth transitions between samples while preserving genuine silence.
- Use device TTS start/progress/completion callbacks for approximate articulation during fallback speech. Word progress can drive an approximation but does not provide phoneme timing.
- Return to the resting mouth on completion, interruption, navigation and errors.
- Ensure replay uses the same animation path as the original answer.
- Use timed visemes if supplied. Avoid claiming exact phoneme synchronization from amplitude alone.

### Expression

Retain the approved artwork. Introduce gentle, clearly visible changes for listening, thinking and speaking using matching eye and eyebrow artwork where needed. Keep blinking and head movement subtle. Expression follows interaction state, without claiming to infer the patient's emotions.

## Verification and acceptance

- A long multi-turn conversation never scrolls the avatar away.
- Long captions remain readable within their own panel.
- Mouth opening visibly varies during actual server speech and closes during pauses.
- Device speech fallback also has visible approximate articulation.
- Replay, interruption, failures and back navigation reset animation correctly.
- Test Tamil, English and code-mixed replies, using live Sarvam on the Pixel 7.
- Check short screens and large text settings for overflow and reachable controls.
- Capture phone video demonstrating the fixed avatar, changing captions and synchronized speech.
- Report audible playback and synchronization only after observing them on the device.
- Push and deploy after checks pass, then verify the hosted bundle matches the tested code.

## Implementation order

1. Reproduce and diagnose missing mouth movement on the Pixel 7.
2. Repair playback-driven animation and fallback handling.
3. Separate the avatar, caption and controls into fixed layout regions.
4. Add hidden history and preserve accessible complete text.
5. Verify long conversations and voice behavior, record evidence, then publish.

## Implementation verification

Implemented the fixed avatar, bounded current-caption panel, separate history sheet and compact controls. Server audio position now updates every 40 ms. Device speech uses approximate articulation from speech lifecycle/progress callbacks. Actual playback start triggers the speaking state. Stop and completion reset the mouth.

Validated on the USB-connected Pixel 7 with a live Sarvam reply about the fictional Meena wedding memory. Observed an open mouth while speaking and the complete current reply in the independent caption region. History displayed the user turn and assistant reply. Saved a silent device recording at docs/demo/avatar-live-playback.mp4. Live Sarvam status reported all three model services available. The diagnostic WAV was mono PCM16 at 22050 Hz. The temporary diagnostic pairing was revoked afterward.

Flutter tests passed 12 tests and analysis of the changed Dart files passed. Large-text and short-device coverage, multilingual microphone input and audible phoneme accuracy need further verification. Amplitude-driven mouth movement approximates articulation. It does not identify phonemes.
