import 'dart:typed_data';

import 'package:aunim/services/avatar_speech.dart';
import 'package:aunim/services/speech_envelope.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('speech envelope interpolates between playback samples', () {
    final envelope = SpeechEnvelope([0, 1, 0], 20);
    expect(envelope.at(const Duration(milliseconds: 10)), .5);
    expect(envelope.at(const Duration(milliseconds: 20)), 1);
    expect(envelope.at(const Duration(milliseconds: 30)), .5);
    expect(envelope.at(const Duration(milliseconds: 60)), 0);
  });

  test('cue track validates and interpolates absolute timestamps', () {
    final track = AvatarCueTrack.parse({
      'version': 1,
      'cues': [
        [0, 'MBP'],
        [100, 'AH'],
        [250, 'REST'],
      ],
    })!;
    expect(track.at(Duration.zero).to, Viseme.mbp);
    expect(track.at(const Duration(milliseconds: 116)).from, Viseme.mbp);
    expect(track.at(const Duration(milliseconds: 116)).mix, .5);
    expect(track.at(const Duration(milliseconds: 300)).to, Viseme.rest);
  });

  test('invalid cue tracks fall back safely', () {
    for (final cues in [
      <dynamic>[],
      [
        [-1, 'AH'],
      ],
      [
        [0, 'AH'],
        [0, 'EE'],
      ],
      [
        [0, 'unknown'],
      ],
      [
        [0, 'AH', 'extra'],
      ],
    ]) {
      expect(AvatarCueTrack.parse({'version': 1, 'cues': cues}), isNull);
    }
  });

  test('PCM WAV envelope opens during sound and rests during silence', () {
    final bytes = Uint8List(44 + 640 * 2);
    final data = ByteData.sublistView(bytes);
    void tag(int offset, String text) =>
        bytes.setRange(offset, offset + 4, text.codeUnits);
    tag(0, 'RIFF');
    data.setUint32(4, bytes.length - 8, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, 8000, Endian.little);
    data.setUint32(28, 16000, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    data.setUint32(40, 1280, Endian.little);
    for (var i = 0; i < 320; i++) {
      data.setInt16(44 + i * 2, 12000, Endian.little);
    }
    final envelope = SpeechEnvelope.fromWav(bytes)!;
    expect(envelopePose(envelope, Duration.zero).mix, greaterThan(.5));
    expect(
      envelopePose(envelope, const Duration(milliseconds: 40)),
      restingMouth,
    );
    expect(SpeechEnvelope.fromWav([1, 2, 3]), isNull);
  });
}
