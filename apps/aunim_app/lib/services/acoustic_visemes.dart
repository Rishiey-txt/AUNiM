// MFCC and Gaussian viseme classification adapted from HeadAudio.
// Copyright (c) 2025 Mika Suominen. MIT license in assets/companion/headaudio/LICENSE.
import 'dart:math' as math;
import 'dart:typed_data';

import 'avatar_speech.dart';

/// Offline analysis of the same PCM that is sent to the player. No microphone
/// data is uploaded. Unsupported audio or models leave the envelope fallback on.
class AcousticVisemes {
  static List<(int, Viseme)>? analyze(Uint8List wav, Uint8List model) {
    if (model.length < 368 || model.length % 368 != 0 || wav.length < 44) {
      return null;
    }
    final data = ByteData.sublistView(wav);
    String tag(int p) => String.fromCharCodes(wav.sublist(p, p + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
    int rate = 0, channels = 0, bits = 0, format = 0, start = 0, length = 0;
    for (int p = 12; p + 8 <= wav.length;) {
      final n = data.getUint32(p + 4, Endian.little), b = p + 8;
      if (tag(p) == 'fmt ' && n >= 16 && b + 16 <= wav.length) {
        format = data.getUint16(b, Endian.little);
        channels = data.getUint16(b + 2, Endian.little);
        rate = data.getUint32(b + 4, Endian.little);
        bits = data.getUint16(b + 14, Endian.little);
      } else if (tag(p) == 'data') {
        start = b;
        length = math.min(n, wav.length - b);
      }
      if (n > wav.length - b) break;
      p = b + n + (n.isOdd ? 1 : 0);
    }
    if (format != 1 ||
        bits != 16 ||
        channels < 1 ||
        channels > 8 ||
        rate < 8000 ||
        rate > 192000 ||
        start == 0 ||
        length < channels * 2) {
      return null;
    }
    final frames = length ~/ (channels * 2);
    final count = frames * 16000 ~/ rate;
    if (count < 512 || count > 16000 * 180) return null;
    final samples = Float64List(count);
    double sample(int i) =>
        data.getInt16(start + i * channels * 2, Endian.little) / 32768;
    double previous = 0;
    for (int i = 0; i < count; i++) {
      final at = i * rate / 16000;
      final j = at.floor();
      final raw =
          sample(j) * (1 - (at - j)) +
          sample(math.min(j + 1, frames - 1)) * (at - j);
      samples[i] = raw - .97 * previous;
      previous = raw;
    }
    final m = ByteData.sublistView(model);
    final prototypes = <(int, List<double>, List<double>)>[];
    for (int p = 0; p + 368 <= model.length; p += 368) {
      final id = m.getUint8(p + 7);
      if (id > 14) return null;
      prototypes.add((
        id,
        List.generate(12, (i) => m.getFloat32(p + 8 + i * 4, Endian.little)),
        List.generate(78, (i) => m.getFloat32(p + 56 + i * 4, Endian.little)),
      ));
    }
    final features = _Features();
    final votes = List<int>.filled(6, 14);
    final cues = <(int, Viseme)>[];
    Viseme last = Viseme.rest;
    int candidate = 14, candidateSince = 0;
    for (
      int offset = 0, index = 0;
      offset + 512 <= count;
      offset += 256, index++
    ) {
      final (vector, energy) = features.compute(samples, offset);
      int best = 14;
      double distance = double.infinity;
      if (energy > -6) {
        for (final (id, mean, inverse) in prototypes) {
          double d = 0;
          int k = 0;
          final diff = List.generate(12, (i) => vector[i] - mean[i]);
          for (int i = 0; i < 12; i++) {
            for (int j = 0; j < i; j++) {
              d += 2 * inverse[k++] * diff[i] * diff[j];
            }
            d += inverse[k++] * diff[i] * diff[i];
          }
          if (id == 14) d /= 1.2;
          if (d < distance) {
            distance = d;
            best = id;
          }
        }
      }
      votes[index % votes.length] = best;
      final counts = List<int>.filled(15, 0);
      for (final vote in votes) {
        counts[vote]++;
      }
      best = votes.last;
      for (int i = 0; i < 15; i++) {
        if (counts[i] > counts[best]) best = i;
      }
      final ms = (offset + 256) * 1000 ~/ 16000;
      if (best != candidate) {
        candidate = best;
        candidateSince = ms;
      }
      // Suppress rapid pose flicker while retaining short closures.
      if (ms - candidateSince >= 48 || best == 14) {
        final shape = _shape(best);
        if (shape != last) {
          cues.add((math.max(0, candidateSince - 16), shape));
          last = shape;
        }
      }
    }
    return cues.isEmpty ? null : cues;
  }

  static Viseme _shape(int id) => switch (id) {
    0 => Viseme.ah,
    1 || 2 => Viseme.ee,
    3 => Viseme.oh,
    4 => Viseme.oo,
    5 => Viseme.mbp,
    6 => Viseme.sz,
    7 || 8 => Viseme.ltd,
    9 => Viseme.fv,
    10 || 11 || 12 || 13 => Viseme.ltd,
    _ => Viseme.rest,
  };
}

/// 512-point Hamming FFT, 40 mel bands and 12 liftered MFCCs.
class _Features {
  static const n = 512;
  final window = List.generate(
    n,
    (i) => .54 - .46 * math.cos(2 * math.pi * i / (n - 1)),
  );
  final real = Float64List(n), imaginary = Float64List(n);
  final cosines = List.generate(n ~/ 2, (i) => math.cos(2 * math.pi * i / n));
  final sines = List.generate(n ~/ 2, (i) => -math.sin(2 * math.pi * i / n));
  final filters = _filters();
  final dct = List.generate(
    12,
    (i) => List.generate(
      40,
      (j) =>
          math.sqrt(2 / 40) *
          math.cos(math.pi * (i + 1) * (j + .5) / 40) *
          (1 + 11 * math.sin(math.pi * (i + 1) / 22)),
    ),
  );
  static List<List<double>> _filters() {
    double mel(double f) => 2595 * math.log(1 + f / 700) / math.ln10;
    final lo = mel(30), hi = mel(7800);
    final bins = List.generate(
      42,
      (i) =>
          (700 *
                  (math.pow(10, (lo + (hi - lo) * i / 41) / 2595) - 1) /
                  16000 *
                  n)
              .floor(),
    );
    return List.generate(
      40,
      (i) => List.generate(n ~/ 2, (k) {
        if (k >= bins[i] && k < bins[i + 1]) {
          return (k - bins[i]) / (bins[i + 1] - bins[i]);
        }
        if (k >= bins[i + 1] && k < bins[i + 2]) {
          return (bins[i + 2] - k) / (bins[i + 2] - bins[i + 1]);
        }
        return 0.0;
      }),
    );
  }

  (List<double>, double) compute(Float64List samples, int offset) {
    for (int i = 0, j = 0; i < n; i++) {
      real[j] = samples[offset + i] * window[i];
      imaginary[j] = 0;
      int bit = n >> 1;
      while (bit > 0 && (j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
    }
    for (int half = 1; half < n; half <<= 1) {
      final step = half * 2, stride = n ~/ step;
      for (int k = 0; k < half; k++) {
        final c = cosines[k * stride], s = sines[k * stride];
        for (int j = k; j < n; j += step) {
          final b = j + half;
          final r = real[b] * c - imaginary[b] * s;
          final v = real[b] * s + imaginary[b] * c;
          real[b] = real[j] - r;
          imaginary[b] = imaginary[j] - v;
          real[j] += r;
          imaginary[j] += v;
        }
      }
    }
    final power = List.generate(
      n ~/ 2,
      (i) => (real[i] * real[i] + imaginary[i] * imaginary[i]) / n,
    );
    final energy = math.log(power.reduce((a, b) => a + b) + 1e-10) / math.ln10;
    final bands = List.generate(40, (i) {
      double sum = 0;
      for (int k = 0; k < n ~/ 2; k++) {
        sum += power[k] * filters[i][k];
      }
      return math.log(sum + 1e-10) / math.ln10;
    });
    return (
      List.generate(12, (i) {
        double sum = 0;
        for (int j = 0; j < 40; j++) {
          sum += dct[i][j] * bands[j];
        }
        final e = math.exp(-2 * sum.abs());
        return sum.sign * (1 - e) / (1 + e);
      }),
      energy,
    );
  }
}
