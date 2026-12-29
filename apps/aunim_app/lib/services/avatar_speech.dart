import 'speech_envelope.dart';

enum Viseme { rest, ah, ee, oh, oo, mbp, fv, ltd, sz }

typedef MouthPose = ({Viseme from, Viseme to, double mix});
const restingMouth = (from: Viseme.rest, to: Viseme.rest, mix: 1.0);

/// Each cue uses an absolute millisecond offset into one audio segment.
class AvatarCueTrack {
  AvatarCueTrack._(this.cues);
  final List<(int, Viseme)> cues;

  static AvatarCueTrack? fromAcoustic(List<(int, Viseme)>? cues) =>
      cues == null || cues.isEmpty ? null : AvatarCueTrack._(cues);

  static AvatarCueTrack? parse(Object? data) {
    if (data is! Map || data['version'] != 1 || data['cues'] is! List) {
      return null;
    }
    final cues = <(int, Viseme)>[];
    var previous = -1;
    for (final cue in data['cues'] as List) {
      if (cue is! List || cue.length != 2 || cue[0] is! int) return null;
      final time = cue[0] as int;
      final shape = Viseme.values
          .where((v) => v.name.toUpperCase() == cue[1])
          .firstOrNull;
      if (time <= previous || shape == null) return null;
      cues.add((time, shape));
      previous = time;
    }
    return cues.isEmpty ? null : AvatarCueTrack._(cues);
  }

  MouthPose at(Duration position) {
    final ms = position.inMilliseconds;
    var low = 0, high = cues.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (cues[mid].$1 <= ms) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return restingMouth;
    final (start, shape) = cues[low - 1];
    return (
      from: low < 2 ? Viseme.rest : cues[low - 2].$2,
      to: shape,
      mix: ((ms - start) / 32).clamp(0.0, 1.0),
    );
  }
}

MouthPose envelopePose(SpeechEnvelope? envelope, Duration position) {
  final level = envelope?.at(position) ?? 0;
  if (level <= .02) return restingMouth;
  return (from: Viseme.rest, to: Viseme.ah, mix: level);
}
