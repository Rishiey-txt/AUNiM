import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/api.dart';
import 'voice_activity_detector.dart';
import 'avatar_speech.dart';
import 'acoustic_visemes.dart';
import 'speech_envelope.dart';

List<(int, Viseme)>? _analyzeVisemes((Uint8List, Uint8List) input) =>
    AcousticVisemes.analyze(input.$1, input.$2);

class Recording {
  Recording(this.bytes, this.mime, this.durationMs);
  final List<int> bytes;
  final String mime;
  final int durationMs;
}

/// Audio I/O for the companion: push-to-talk capture with silence end-pointing (T4.1), playback of server TTS
/// (IndicF5) and the device's own voice and recogniser as fallbacks (D1 profile P1).
class AudioService {
  AudioService._();
  static final instance = AudioService._();

  final _player = AudioPlayer();
  final _alarm = AudioPlayer();
  final _tts = FlutterTts();
  final _stt = SpeechToText();
  AudioRecorder? _rec;
  bool _sttReady = false;
  bool _speaking = false;
  StreamSubscription<Amplitude>? _ampSub;
  Completer<void>? _playDone;
  final avatarMouth = ValueNotifier<MouthPose>(restingMouth);
  int _outputGeneration = 0;
  final playbackActive = ValueNotifier(false);
  Future<Uint8List>? _visemeModel;
  Timer? _deviceMouthTimer;
  bool _deviceVoiceActive = false;

  bool get speaking => _speaking;

  Future<void> init() async {
    _player.positionUpdater = TimerPositionUpdater(
      getPosition: _player.getCurrentPosition,
      interval: const Duration(milliseconds: 20),
    );
    _tts.setStartHandler(() {
      if (!_deviceVoiceActive) return;
      playbackActive.value = true;
      _startDeviceMouth();
    });
    _tts.setProgressHandler((text, start, end, word) {
      if (_deviceVoiceActive) _startDeviceMouth();
    });
    _tts.setCompletionHandler(_resetDeviceMouth);
    _tts.setCancelHandler(_resetDeviceMouth);
    _tts.setErrorHandler((_) => _resetDeviceMouth());
    try {
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
    _player.onPlayerComplete.listen((_) {
      final done = _playDone;
      if (done != null && !done.isCompleted) done.complete();
    });
  }

  void _startDeviceMouth() {
    _deviceMouthTimer?.cancel();
    var ticks = 0;
    // Approximate articulation only. Device TTS exposes word progress, not phones.
    _deviceMouthTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!_deviceVoiceActive) return;
      ticks++;
      avatarMouth.value = (
        from: Viseme.rest,
        to: Viseme.ah,
        mix: .2 + .75 * math.sin(ticks * .62).abs(),
      );
    });
  }

  void _resetDeviceMouth() {
    _deviceMouthTimer?.cancel();
    avatarMouth.value = restingMouth;
    playbackActive.value = false;
  }

  // ---------------------------------------------------------------- output

  double _rate(String speed) {
    // Platform engines use different scales; slow is ~0.8x of each platform's normal (D6).
    final normal = kIsWeb
        ? 1.0
        : (defaultTargetPlatform == TargetPlatform.iOS ? 0.5 : 0.5);
    return speed == 'slow' ? normal * 0.8 : normal;
  }

  Future<bool> speakDevice(
    String text,
    String locale, {
    String speed = 'slow',
  }) async {
    _speaking = true;
    _deviceVoiceActive = true;
    try {
      await _tts.setLanguage(locale);
      await _tts.setSpeechRate(_rate(speed));
      await _tts.setPitch(1.0);
      final result = await _tts.speak(text);
      return result != 0;
    } catch (_) {
      return false;
    } finally {
      _deviceVoiceActive = false;
      _resetDeviceMouth();
      _speaking = false;
    }
  }

  Future<bool> playUrl(String url, {AvatarCueTrack? cueTrack}) async {
    _speaking = true;
    final done = Completer<void>();
    _playDone = done;
    StreamSubscription<Duration>? positions;
    try {
      // Fetch through the same API client used by the app. Some Android media
      // players cannot open signed URLs or local HTTP endpoints directly.
      final bytes = await Api.instance
          .fetchBytes(url)
          .timeout(const Duration(seconds: 20));
      if (identical(_playDone, done) && bytes.isNotEmpty) {
        var track = cueTrack;
        if (track == null) {
          try {
            _visemeModel ??= rootBundle
                .load('assets/companion/headaudio/model-en-mixed.bin')
                .then(
                  (data) => data.buffer.asUint8List(
                    data.offsetInBytes,
                    data.lengthInBytes,
                  ),
                );
            final model = await _visemeModel!;
            final cues = await compute(_analyzeVisemes, (
              Uint8List.fromList(bytes),
              model,
            )).timeout(const Duration(seconds: 5));
            track = AvatarCueTrack.fromAcoustic(cues);
          } catch (_) {
            // Keep playback available if model loading or analysis fails.
          }
        }
        if (!identical(_playDone, done)) return false;
        final envelope = track == null ? SpeechEnvelope.fromWav(bytes) : null;
        avatarMouth.value = restingMouth;
        positions = _player.onPositionChanged.listen((position) {
          if (identical(_playDone, done)) {
            avatarMouth.value =
                track?.at(position) ?? envelopePose(envelope, position);
          }
        });
        await _player.play(BytesSource(Uint8List.fromList(bytes)));
        if (identical(_playDone, done)) playbackActive.value = true;
        await done.future.timeout(const Duration(minutes: 2));
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      await positions?.cancel();
      if (identical(_playDone, done)) {
        _playDone = null;
        playbackActive.value = false;
        avatarMouth.value = restingMouth;
      }
      _speaking = false;
    }
  }

  Future<void> playFile(String path) async {
    _speaking = true;
    final done = Completer<void>();
    _playDone = done;
    try {
      await _player.play(DeviceFileSource(path));
      await done.future.timeout(const Duration(minutes: 10));
    } catch (_) {
    } finally {
      if (identical(_playDone, done)) _playDone = null;
      _speaking = false;
    }
  }

  /// Play every reply segment, falling back to device speech if audio fails.
  /// Returns false if no voice could play the reply.
  Future<bool> playSegments(
    List<dynamic> segments, {
    String speed = 'slow',
    String? fallbackText,
    String fallbackLocale = 'en-IN',
  }) async {
    final generation = _outputGeneration;
    if (segments.isEmpty) {
      return fallbackText != null &&
          await speakDevice(fallbackText, fallbackLocale, speed: speed);
    }
    var played = false;
    for (final value in segments) {
      if (generation != _outputGeneration) return false;
      if (value is! Map) continue;
      final s = value;
      var ok = false;
      if (s['audio_url'] is String) {
        ok = await playUrl(
          s['audio_url'] as String,
          cueTrack: AvatarCueTrack.parse(s['lip_sync']),
        );
      }
      if (generation != _outputGeneration) return false;
      if (!ok) {
        final device = s['device_tts'];
        final text = device is Map ? device['text'] : s['text'];
        final locale = device is Map ? device['locale'] : _localeFor(s['lang']);
        if (text is String && text.trim().isNotEmpty) {
          ok = await speakDevice(
            text,
            locale is String ? locale : fallbackLocale,
            speed: speed,
          );
        }
      }
      played = played || ok;
    }
    return played;
  }

  String _localeFor(dynamic lang) {
    if (lang == 'ta-Latn') return 'en-IN';
    if (lang is String && lang.length == 2) return '$lang-IN';
    return 'en-IN';
  }

  Future<void> stopOutput() async {
    _outputGeneration++;
    _deviceVoiceActive = false;
    _resetDeviceMouth();
    avatarMouth.value = restingMouth;
    _speaking = false;
    final done = _playDone;
    _playDone = null;
    try {
      await _player.stop();
      await _tts.stop();
    } catch (_) {}
    if (done != null && !done.isCompleted) done.complete();
  }

  Future<void> chime() async {
    try {
      await _alarm.play(AssetSource('sounds/chime.wav'));
    } catch (_) {}
  }

  Future<void> sosAlarm({bool loop = true}) async {
    try {
      await _alarm.setReleaseMode(
        loop ? ReleaseMode.loop : ReleaseMode.release,
      );
      await _alarm.setVolume(1.0);
      await _alarm.play(AssetSource('sounds/sos_alert.wav'));
    } catch (_) {}
  }

  Future<void> stopAlarm() async {
    try {
      await _alarm.stop();
      await _alarm.setReleaseMode(ReleaseMode.release);
    } catch (_) {}
  }

  // ---------------------------------------------------------------- input

  Future<bool> micPermission() async {
    _rec ??= AudioRecorder();
    try {
      return await _rec!.hasPermission();
    } catch (_) {
      return false;
    }
  }

  /// Record until [silence] after speech, [maxDuration], or [stopSignal] completes. Returns null if nothing heard.
  Future<Recording?> record({
    Duration silence = const Duration(milliseconds: 1200),
    Duration maxDuration = const Duration(seconds: 45),
    Future<void>? stopSignal,
    void Function(double level)? onLevel,
  }) async {
    _rec ??= AudioRecorder();
    if (!await micPermission()) {
      throw ApiError(-1, 'mic_denied', 'Microphone permission denied');
    }
    final encoder = kIsWeb ? AudioEncoder.opus : AudioEncoder.aacLc;
    final mime = kIsWeb ? 'audio/webm' : 'audio/mp4';
    String path = '';
    if (!kIsWeb) {
      final dir = await getTemporaryDirectory();
      path = '${dir.path}/talk_${DateTime.now().millisecondsSinceEpoch}.m4a';
    }
    final started = DateTime.now();
    await _rec!.start(
      RecordConfig(
        encoder: encoder,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 48000,
      ),
      path: path,
    );
    final done = Completer<void>();
    final detector = VoiceActivityDetector(
      silence: silence,
      calibrateNoise: true,
    );
    final clock = Stopwatch()..start();
    final initialSilence = Timer(const Duration(seconds: 8), () {
      if (!detector.heardSpeech && !done.isCompleted) done.complete();
    });
    _ampSub = _rec!
        .onAmplitudeChanged(const Duration(milliseconds: 50))
        .listen(
          (a) {
            final db = a.current;
            onLevel?.call(((db + 60) / 60).clamp(0.0, 1.0));
            if (detector.sample(db, clock.elapsed) && !done.isCompleted) {
              done.complete();
            }
          },
          onError: (_) {
            if (!done.isCompleted) done.complete();
          },
        );
    final timer = Timer(maxDuration, () {
      if (!done.isCompleted) done.complete();
    });
    stopSignal?.then((_) {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    timer.cancel();
    initialSilence.cancel();
    await _ampSub?.cancel();
    final out = await _rec!.stop();
    final ms = DateTime.now().difference(started).inMilliseconds;
    clock.stop();
    if (out == null || !detector.heardSpeech) return null;
    final bytes = kIsWeb
        ? await Api.instance.fetchBytes(out)
        : await _readFile(out);
    return Recording(bytes, mime, ms);
  }

  Future<void> cancelRecording() async {
    try {
      await _ampSub?.cancel();
      await _rec?.cancel();
    } catch (_) {}
  }

  Future<List<int>> _readFile(String path) async => await AudioFiles.read(path);

  /// Device speech recognition (used for English, and as a fallback when the server recogniser is unavailable).
  Future<String?> listenDevice(
    String localeId, {
    Future<void>? stopSignal,
    void Function(String partial)? onPartial,
  }) async {
    if (!_sttReady) {
      try {
        _sttReady = await _stt.initialize();
      } catch (_) {
        _sttReady = false;
      }
    }
    if (!_sttReady) return null;
    final done = Completer<String?>();
    String last = '';
    await _stt.listen(
      onResult: (r) {
        last = r.recognizedWords;
        onPartial?.call(last);
        if (r.finalResult && !done.isCompleted) done.complete(last);
      },
      listenOptions: SpeechListenOptions(
        partialResults: true,
        cancelOnError: true,
        localeId: localeId,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 2),
      ),
    );
    stopSignal?.then((_) async {
      await _stt.stop();
      if (!done.isCompleted) done.complete(last);
    });
    _stt.statusListener = (s) {
      if ((s == 'done' || s == 'notListening') && !done.isCompleted) {
        Future.delayed(const Duration(milliseconds: 400), () {
          if (!done.isCompleted) done.complete(last);
        });
      }
    };
    final text = await done.future.timeout(
      const Duration(seconds: 25),
      onTimeout: () => last,
    );
    return (text ?? '').trim().isEmpty ? null : text!.trim();
  }
}

/// File reads isolated so the web build never touches dart:io.
class AudioFiles {
  static Future<List<int>> Function(String path) read = (_) async => <int>[];
}
