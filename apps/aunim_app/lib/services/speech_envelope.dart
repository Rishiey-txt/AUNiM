import 'dart:math' as math;
import 'dart:typed_data';

/// Short RMS windows from PCM WAV audio. Unsupported formats return null.
class SpeechEnvelope {
  SpeechEnvelope(this.levels, this.windowMs);
  final List<double> levels;
  final int windowMs;

  double at(Duration position) {
    if (levels.isEmpty) return 0;
    final frame = position.inMicroseconds / (windowMs * 1000);
    final i = frame.floor();
    if (i < 0 || i >= levels.length) return 0;
    final next = i + 1 < levels.length ? levels[i + 1] : 0.0;
    return levels[i] + (next - levels[i]) * (frame - i);
  }

  static SpeechEnvelope? fromWav(List<int> bytes) {
    if (bytes.length < 44) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    String tag(int i) => String.fromCharCodes(bytes.sublist(i, i + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
    var rate = 0, channels = 0, bits = 0, format = 0;
    var start = 0, length = 0;
    for (var p = 12; p + 8 <= bytes.length;) {
      final size = data.getUint32(p + 4, Endian.little);
      final body = p + 8;
      if (tag(p) == 'fmt ' && size >= 16 && body + 16 <= bytes.length) {
        format = data.getUint16(body, Endian.little);
        channels = data.getUint16(body + 2, Endian.little);
        rate = data.getUint32(body + 4, Endian.little);
        bits = data.getUint16(body + 14, Endian.little);
      } else if (tag(p) == 'data') {
        start = body;
        length = math.min(size, bytes.length - body);
      }
      if (size > bytes.length - body) {
        break;
      }
      p = body + size + (size.isOdd ? 1 : 0);
    }
    if (format != 1 ||
        bits != 16 ||
        channels < 1 ||
        channels > 8 ||
        rate < 8000 ||
        rate > 192000 ||
        start == 0) {
      return null;
    }
    const windowMs = 20;
    final frameBytes = channels * 2;
    final windowBytes = math.max(1, rate * windowMs ~/ 1000) * frameBytes;
    final levels = <double>[];
    for (var p = start; p + frameBytes <= start + length; p += windowBytes) {
      var sum = 0.0, count = 0;
      final end = math.min(p + windowBytes, start + length);
      // Sample the first channel for playback-aligned articulation.
      for (var q = p; q + 2 <= end; q += frameBytes) {
        final sample = data.getInt16(q, Endian.little) / 32768;
        sum += sample * sample;
        count++;
      }
      levels.add(count == 0 ? 0 : math.sqrt(sum / count));
    }
    if (levels.isEmpty) return null;
    final peak = levels.reduce(math.max);
    final scale = math.max(0.045, peak * 0.75);
    return SpeechEnvelope(
      levels.map((v) => ((v - 0.008) / scale).clamp(0.0, 1.0)).toList(),
      windowMs,
    );
  }
}
