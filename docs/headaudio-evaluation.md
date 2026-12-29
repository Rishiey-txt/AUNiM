# HeadAudio evaluation

The approved illustrated avatar remains in place. TalkingHead requires a rigged
3D model and WebGL, which would change the character and add a rendering bridge
to the native Flutter app.

HeadAudio's MIT-licensed MFCC and Gaussian classifier can distinguish several
mouth classes from the actual synthesized audio. We adapted its feature
extraction and classifier to Dart and bundled its English mixed prototype model
from https://github.com/met4citizen/HeadAudio at fda35c9b21197001787ddebdc877e0cd05ffc52e.
The upstream copyright and license are in
`apps/aunim_app/assets/companion/headaudio/LICENSE`.

The app analyzes PCM WAV in a background isolate on native platforms before
playback, then follows player position with the generated cues. Server-provided
cues take precedence. Unsupported audio, missing models, timeouts and analysis
errors fall back to the amplitude envelope. Device TTS remains approximate.
Only three illustrated mouth poses are available, so several classes share a
pose. The English model has not been validated for Tamil or other Sarvam
languages. Listening tests across languages and on-device timing measurements
are needed before claiming phoneme accuracy. Web compute runs on the main
thread and may briefly delay playback.

Microphone turn detection remains separate. It calibrates a short ambient
baseline and stops after sustained speech followed by a pause, with existing
maximum and initial-silence timeouts.
