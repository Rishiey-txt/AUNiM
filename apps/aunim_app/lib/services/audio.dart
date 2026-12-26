import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/api.dart';
import '../core/config.dart';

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

  bool get speaking => _speaking;

  Future<void> init() async {
    try {
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {}
    _player.onPlayerComplete.listen((_) {
      final done = _playDone;
      if (done != null && !done.isCompleted) done.complete();
    });
  }

  // ---------------------------------------------------------------- output

  double _rate(String speed) {
    // Platform engines use different scales; slow is ~0.8x of each platform's normal (D6).
    final normal = kIsWeb
        ? 1.0
        : (defaultTargetPlatform == TargetPlatform.iOS ? 0.5 : 0.5);
    return speed == 'slow' ? normal * 0.8 : normal;
  }

  Future<void> speakDevice(
    String text,
    String locale, {
    String speed = 'slow',
  }) async {
    _speaking = true;
    try {
      await _tts.setLanguage(locale);
      await _tts.setSpeechRate(_rate(speed));
      await _tts.setPitch(1.0);
      await _tts.speak(text);
    } catch (_) {
    } finally {
      _speaking = false;
    }
  }

  Future<void> playUrl(String url) async {
    _speaking = true;
    final done = Completer<void>();
    _playDone = done;
    try {
      await _player.play(UrlSource(AppConfig.resolve(url)));
      await done.future.timeout(const Duration(minutes: 5));
    } catch (_) {
    } finally {
      if (identical(_playDone, done)) _playDone = null;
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

  /// Speak a server reply: IndicF5 audio segments when available, device voice otherwise.
  Future<void> playSegments(
    List<dynamic> segments, {
    String speed = 'slow',
  }) async {
    for (final s in segments.cast<Map<String, dynamic>>()) {
      if (s['audio_url'] != null) {
        await playUrl(s['audio_url'] as String);
      } else if (s['device_tts'] is Map) {
        final d = s['device_tts'] as Map;
        await speakDevice(
          d['text'] as String,
          d['locale'] as String,
          speed: speed,
        );
      }
    }
  }

  Future<void> stopOutput() async {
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
    Duration silence = const Duration(milliseconds: 1600),
    Duration maxDuration = const Duration(seconds: 15),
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
    var heard = false;
    DateTime? quietSince;
    _ampSub = _rec!
        .onAmplitudeChanged(const Duration(milliseconds: 150))
        .listen((a) {
          final db = a.current;
          onLevel?.call(((db + 60) / 60).clamp(0.0, 1.0));
          if (db > -38) {
            heard = true;
            quietSince = null;
          } else if (heard) {
            quietSince ??= DateTime.now();
            if (DateTime.now().difference(quietSince!) > silence &&
                !done.isCompleted) {
              done.complete();
            }
          }
        });
    final timer = Timer(maxDuration, () {
      if (!done.isCompleted) done.complete();
    });
    stopSignal?.then((_) {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    timer.cancel();
    await _ampSub?.cancel();
    final out = await _rec!.stop();
    final ms = DateTime.now().difference(started).inMilliseconds;
    if (out == null || !heard) return null;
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
