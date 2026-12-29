/// Detect a sustained voice onset followed by a pause using recorder dB samples.
/// Short spikes do not start a turn. A resumed utterance resets the pause.
class VoiceActivityDetector {
  VoiceActivityDetector({
    this.thresholdDb = -38,
    this.calibrateNoise = false,
    this.onset = const Duration(milliseconds: 150),
    this.silence = const Duration(milliseconds: 1200),
  });

  final double thresholdDb;
  final bool calibrateNoise;
  double? _noiseFloor;
  double get effectiveThreshold => calibrateNoise && _noiseFloor != null
      ? (_noiseFloor! + 10).clamp(-50.0, -18.0)
      : thresholdDb;
  final Duration onset;
  final Duration silence;
  Duration? _voiceSince;
  Duration? _quietSince;
  bool heardSpeech = false;

  /// [elapsed] must be monotonic time since recording began.
  bool sample(double db, Duration elapsed) {
    // Android recorders can report -Infinity for digital silence.
    // Ignoring it prevents an utterance from ever reaching its silence timeout.
    if (db.isNaN || db == double.infinity) return false;
    if (db == double.negativeInfinity) db = -120;
    if (calibrateNoise && elapsed < const Duration(milliseconds: 350)) {
      if (db > -85) {
        _noiseFloor = _noiseFloor == null || db < _noiseFloor!
            ? db
            : _noiseFloor;
      }
      return false;
    }
    if (db > effectiveThreshold) {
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
