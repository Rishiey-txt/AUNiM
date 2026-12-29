import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aunim/services/acoustic_visemes.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List toneWav() {
  const rate = 22050, frames = 22050;
  final bytes = Uint8List(44 + frames * 2);
  final data = ByteData.sublistView(bytes);
  void tag(int p, String text) => bytes.setRange(p, p + 4, text.codeUnits);
  tag(0, 'RIFF');
  data.setUint32(4, bytes.length - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, frames * 2, Endian.little);
  for (int i = 0; i < frames ~/ 2; i++) {
    data.setInt16(
      44 + i * 2,
      (10000 * math.sin(2 * math.pi * 400 * i / rate)).round(),
      Endian.little,
    );
  }
  return bytes;
}

void main() {
  final model = File('assets/companion/headaudio/model-en-mixed.bin')
      .readAsBytesSync();
  test('analyzes PCM into ordered cues and rejects invalid input', () {
    expect(AcousticVisemes.analyze(Uint8List(10), model), isNull);
    expect(AcousticVisemes.analyze(toneWav(), Uint8List(12)), isNull);
    final cues = AcousticVisemes.analyze(toneWav(), model)!;
    expect(cues, isNotEmpty);
    for (int i = 1; i < cues.length; i++) {
      expect(cues[i].$1, greaterThan(cues[i - 1].$1));
    }
    expect(cues.last.$1, lessThan(1000));
  });
}
