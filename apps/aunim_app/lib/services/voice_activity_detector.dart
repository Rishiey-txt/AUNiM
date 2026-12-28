/// Detect a sustained voice onset followed by a pause using recorder dB samples.
/// Short spikes do not start a turn. A resumed utterance resets the pause.
class VoiceActivityDetector {
  VoiceActivityDetector({
    this.thresholdDb = -38,
    this.onset = const Duration(milliseconds: 300),
    this.silence = const Duration(milliseconds: 1200),
  });

  final double thresholdDb;
  final Duration onset;
  final Duration silence;
  Duration? _voiceSince;
  Duration? _quietSince;
  bool heardSpeech = false;

  /// [elapsed] must be monotonic time since recording began.
  bool sample(double db, Duration elapsed) {
    if (!db.isFinite) return false;
    if (db > thresholdDb) {
      _voiceSince ??= elapsed;
      if (elapsed - _voiceSince! >= onset) heardSpeech = true;
      _quietSince = null;
    } else {
      _voiceSince = null;
      if (heardSpeech) {
        _quietSince ??= elapsed;
        return elapsed - _quietSince! >= silence;
      }
    }
    return false;
  }
}
