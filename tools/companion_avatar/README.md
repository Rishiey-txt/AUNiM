# AUNiM companion avatar

The patient screen now uses a detailed illustrated 2D character generated from the supplied anime reference. The six-pose sheet is assets/companion/anime_sheet.png. Its implementation is in apps/aunim_app/lib/core/widgets/companion_avatar.dart. Registered eye and mouth regions animate over a stationary portrait with playback-driven mouth blending, blinking and subtle head motion. The sheet provides resting, open and rounded mouths. The nine input visemes map to these three visible shapes. The photographic assets below are retained as source history and are no longer rendered by the patient avatar. A current preview is available at docs/demo/avatar-2d-preview.mp4.

## Previous photographic asset workflow

A transparent photographic puppet for the patient Talk screen. The 627 × 627 base and 444 × 512 overlay atlas decode once per Flutter process, about 2.4 MiB of RGBA pixels combined. The painter samples small rectangles from the atlas and repaints inside a RepaintBoundary. The source portraits and example video stay outside the mobile asset bundle.

## Playback

The Talk screen already passes AudioService.instance.avatarMouth into CompanionAvatar. For another screen, import the widget and pass the same playback notifier.

```dart
CompanionAvatar(
  state: AvatarState.speaking,
  mouth: AudioService.instance.avatarMouth,
  size: 180,
)
```

Request WAV output from Bulbul, decode the base64 audio on the server and make the file available at the reply segment's audio_url. The existing app fetches it through its API client. Sarvam documents the REST audio response and encoding. [Bulbul output formats](https://docs.sarvam.ai/api/api-guides-tutorials/text-to-speech/how-to/set-audio-format-for-output)

For consonant-level articulation, attach a lip_sync object to the **same segment**. Each entry is a pair of absolute integer milliseconds from the start of the decoded recording and a case-sensitive control name. Times must be nonnegative and strictly increasing. The current shape holds until the following cue. Add REST for a pause and at the end. The player blends toward each new shape over 32 ms. Completion and interruption reset the mouth.

```json
{
  "audio_url": "/audio/greeting.wav",
  "lip_sync": {
    "version": 1,
    "cues": [[0, "REST"], [80, "MBP"], [170, "AH"], [350, "REST"]]
  }
}
```

Use manually marked cues or phone timestamps from an aligner that supports the recording's language. Map the **sound the speaker makes** to its visible mouth position. With Tamil, English, Hindi, Telugu, Kannada, Malayalam, Bengali, Gujarati, Marathi, Punjabi, Odia and code-mixed speech such as Tanglish, the renderer uses one timeline across script and language changes. Lengthened vowels hold their shape. For sounds articulated farther back in the mouth, retain the surrounding vowel pose. The nine poses approximate speech at the Talk screen's display size.

| Cue | Visible articulation |
| --- | --- |
| REST | Lips gently together |
| AH | A / AH, jaw open |
| EE | E / EE, lips spread |
| OH | O / OH, rounded opening |
| OO | U / OO, small pursed opening |
| MBP | M / B / P, firm bilabial closure |
| FV | F / V, upper incisors touching lower lip |
| LTD | L / T / D, raised tongue |
| SZ | S / Z, narrow opening with teeth close together |

Missing or malformed cues select the existing local 40 ms RMS envelope for 16-bit PCM WAV. It approximates jaw opening and returns to rest in silence. Exact phone identities require timed cues. For device TTS or an unsupported audio format without cues, the speaking expression uses a resting mouth. Playback position events drive the mouth independently of idle animation. No avatar subscription, network rendering or new Flutter dependency is required.

## Controls and transitions

The widget accepts every state in AvatarState. The Talk screen supplies its conversation states. Other callers can select reassuring explicitly. Each state change blends eyebrow lift, cheek lift, head roll and breathing amplitude over 280 ms. An interrupted transition starts from its current pose.

| State | Expression and motion |
| --- | --- |
| Idle | Warm resting mouth, small breath and occasional blink |
| Listening | Gently raised brows, slight tilt toward the speaker |
| Thinking | Smaller brow lift and slight tilt in the opposite direction |
| Speaking | Playback-driven lips and chin, with cheek and brow response |
| Reassuring | Fuller cheek lift, soft brows and a slight head tilt |
| Offline | Upright, relaxed, stationary portrait |

The named atlas controls are blink, jawOpen, cheekLift, browRaise and the nine mouth names. Strength ranges from zero to one. The runtime adds breathing and head roll around a pivot near the shoulders. Blinks close over 65 ms and open over 115 ms at staggered intervals. The system reduced-motion preference suppresses the ambient motion while speech stays synchronized.

## Artwork and export

The four PNG masters in source/ contain the neutral portrait, matching closed eyes, the nine-cell mouth plate and two refined consonant poses. Edit the masters at their original size and preserve framing. The exporter registers the mouth patches to one common origin, matches the surrounding skin tone, feathers the edges and derives the chin, cheek and brow layers from the portrait.

From the repository root, run the following with Python 3, Pillow, NumPy and OpenCV installed.

```sh
python3 tools/companion_avatar/export.py
```

Outputs are under apps/aunim_app/assets/companion/. The rig.json manifest gives each layer's atlas source rectangle [x, y, width, height] and destination origin [x, y] in portrait pixels. Every mouth shares the same destination rectangle. A drawing tool can reconstruct a full-size editable layer by cropping its source rectangle and placing it at that origin on a transparent 627 × 627 canvas.

## Render the example

The six-second example uses the production Flutter widget. It listens, blinks, says “Hello. I am here with you,” and resumes listening. Its Indian English WAV uses a local system voice and hand-authored cues. Speech starts 1.8 seconds into the video. The JSON timing starts at the beginning of the WAV.

From apps/aunim_app, with Flutter and FFmpeg installed:

```sh
export AVATAR_FRAMES="$(mktemp -d)"
flutter test tool/avatar_preview_test.dart
ffmpeg -y -framerate 25 -i "$AVATAR_FRAMES/%03d.png" \
  -i ../../tools/companion_avatar/example/hello.wav -af 'adelay=1800,apad' \
  -t 6 -c:v libx264 -crf 17 -pix_fmt yuv420p -c:a aac -movflags +faststart \
  ../../tools/companion_avatar/example/companion.mp4
```

The preview uses a warm opaque background for standard MP4 playback. The mobile textures preserve alpha.
