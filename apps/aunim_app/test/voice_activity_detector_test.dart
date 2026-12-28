import 'package:flutter_test/flutter_test.dart';
import 'package:aunim/services/voice_activity_detector.dart';

void main() {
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
