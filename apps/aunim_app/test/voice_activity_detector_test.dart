import 'package:flutter_test/flutter_test.dart';
import 'package:aunim/services/voice_activity_detector.dart';

void main() {
  test('ambient noise does not hold recording open after speech', () {
    final detector = VoiceActivityDetector(calibrateNoise: true);
    detector.sample(-32, const Duration(milliseconds: 50));
    detector.sample(-30, const Duration(milliseconds: 200));
    expect(detector.effectiveThreshold, -22);
    detector.sample(-12, const Duration(milliseconds: 400));
    detector.sample(-12, const Duration(milliseconds: 600));
    expect(detector.heardSpeech, isTrue);
    expect(detector.sample(-30, const Duration(milliseconds: 700)), isFalse);
    expect(detector.sample(-30, const Duration(milliseconds: 1900)), isTrue);
  });

  test('digital silence ends recording after a short utterance', () {
    final detector = VoiceActivityDetector();
    detector.sample(-20, Duration.zero);
    detector.sample(-20, const Duration(milliseconds: 200));
    expect(detector.heardSpeech, isTrue);
    expect(
      detector.sample(
        double.negativeInfinity,
        const Duration(milliseconds: 250),
      ),
      isFalse,
    );
    expect(
      detector.sample(
        double.negativeInfinity,
        const Duration(milliseconds: 1450),
      ),
      isTrue,
    );
  });

  test('ends after speech followed by silence, never on initial silence', () {
    final detector = VoiceActivityDetector();
    var elapsed = Duration.zero;
    bool sample(double db, int ms) {
      elapsed += Duration(milliseconds: ms);
      return detector.sample(db, elapsed);
    }

    for (var i = 0; i < 12; i++) {
      expect(sample(-60, 150), isFalse);
    }
    for (var i = 0; i < 5; i++) {
      expect(sample(-20, 150), isFalse);
    }
    for (var i = 0; i < 8; i++) {
      expect(sample(-60, 150), isFalse);
    }
    expect(sample(-60, 150), isTrue);
    expect(detector.heardSpeech, isTrue);
  });

  test('a brief noise does not end a turn and speech resets the pause', () {
    final detector = VoiceActivityDetector();
    var elapsed = Duration.zero;
    bool sample(double db, int ms) {
      elapsed += Duration(milliseconds: ms);
      return detector.sample(db, elapsed);
    }

    expect(sample(-15, 150), isFalse);
    for (var i = 0; i < 10; i++) {
      expect(sample(-60, 150), isFalse);
    }
    expect(detector.heardSpeech, isFalse);
    for (var i = 0; i < 5; i++) {
      sample(-20, 150);
    }
    for (var i = 0; i < 5; i++) {
      expect(sample(-60, 150), isFalse);
    }
    sample(-20, 150);
    for (var i = 0; i < 5; i++) {
      expect(sample(-60, 150), isFalse);
    }
    expect(sample(-60, 150), isFalse);
  });
}
