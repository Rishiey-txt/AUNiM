import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/avatar_speech.dart';

enum AvatarState { idle, listening, thinking, speaking, reassuring, offline }

class _Rig {
  _Rig(this.base, this.atlas, this.layers);
  final ui.Image base, atlas;
  final Map<String, (Rect, Rect)> layers;
  static final shared = load();

  static Future<_Rig> load() async {
    const dir = 'assets/companion';
    Future<ui.Image> decode(String name) async {
      final data = await rootBundle.load('$dir/$name.webp');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    }

    final regions =
        jsonDecode(await rootBundle.loadString('$dir/rig.json')) as Map;
    final layers = <String, (Rect, Rect)>{};
    for (final entry in regions.entries) {
      final s = (entry.value['src'] as List).cast<num>();
      final d = (entry.value['origin'] as List).cast<num>();
      final src = Rect.fromLTWH(
        s[0].toDouble(),
        s[1].toDouble(),
        s[2].toDouble(),
        s[3].toDouble(),
      );
      layers[entry.key as String] = (
        src,
        Offset(d[0].toDouble(), d[1].toDouble()) & src.size,
      );
    }
    return _Rig(await decode('portrait'), await decode('rig'), layers);
  }
}

// Eyebrow lift, cheek lift, head roll (radians), motion amplitude.
typedef _Expression = ({double brow, double cheek, double roll, double motion});
const _states = {
  AvatarState.idle: (brow: .08, cheek: .12, roll: 0.0, motion: .7),
  AvatarState.listening: (brow: .82, cheek: .24, roll: -.022, motion: .55),
  AvatarState.thinking: (brow: .36, cheek: .0, roll: .018, motion: .48),
  AvatarState.speaking: (brow: .32, cheek: .35, roll: .0, motion: .8),
  AvatarState.reassuring: (brow: .48, cheek: 1.0, roll: -.012, motion: .64),
  AvatarState.offline: (brow: .0, cheek: .0, roll: .0, motion: .0),
};

_Expression _blend(_Expression a, _Expression b, double t) => (
  brow: ui.lerpDouble(a.brow, b.brow, t)!,
  cheek: ui.lerpDouble(a.cheek, b.cheek, t)!,
  roll: ui.lerpDouble(a.roll, b.roll, t)!,
  motion: ui.lerpDouble(a.motion, b.motion, t)!,
);

class CompanionAvatar extends StatefulWidget {
  const CompanionAvatar({
    super.key,
    required this.state,
    this.size = 180,
    this.mouth,
  });
  final AvatarState state;
  final double size;
  final ValueListenable<MouthPose>? mouth;
  @override
  State<CompanionAvatar> createState() => _CompanionAvatarState();
}

class _CompanionAvatarState extends State<CompanionAvatar>
    with TickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 16),
  );
  late final _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  late _Expression _from = _states[widget.state]!;
  bool _still = false;
  _Expression get _pose => _blend(
    _from,
    _states[widget.state]!,
    Curves.easeInOut.transform(_transition.value),
  );

  void _updateClock() {
    if (_still || widget.state == AvatarState.offline) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _updateClock();
  }

  @override
  void didUpdateWidget(CompanionAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _from = _blend(
        _from,
        _states[oldWidget.state]!,
        Curves.easeInOut.transform(_transition.value),
      );
      if (_still) {
        _transition.value = 1;
      } else {
        _transition.forward(from: 0);
      }
      _updateClock();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'AUNiM ${widget.state.name}',
    child: SizedBox.square(
      dimension: widget.size * 1.35,
      child: RepaintBoundary(
        child: FutureBuilder<_Rig>(
          future: _Rig.shared,
          builder: (context, snap) {
            final rig = snap.data;
            if (rig == null) {
              return Image.asset('assets/companion/portrait.webp');
            }
            return AnimatedBuilder(
              animation: Listenable.merge([_clock, _transition, widget.mouth]),
              builder: (_, _) => CustomPaint(
                painter: _Face(
                  rig,
                  _pose,
                  _still ? 0 : _clock.value * 16,
                  widget.state == AvatarState.speaking
                      ? widget.mouth?.value ?? restingMouth
                      : restingMouth,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _Face extends CustomPainter {
  _Face(this.rig, this.pose, this.seconds, this.mouth);
  final _Rig rig;
  final _Expression pose;
  final double seconds;
  final MouthPose mouth;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - edge) / 2, (size.height - edge) / 2);
    canvas.scale(edge / 627);
    final wave = math.sin(seconds * math.pi / 2) * pose.motion;
    canvas.translate(313.5, 610);
    canvas.rotate(pose.roll + .004 * wave);
    canvas.scale(.968, .968 + .004 * wave);
    canvas.translate(-313.5, -610);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImage(rig.base, Offset.zero, paint);
    void layer(String key, double strength) {
      if (strength <= .001) return;
      final (src, dst) = rig.layers[key]!;
      paint.color = Colors.white.withValues(alpha: strength.clamp(0.0, 1.0));
      canvas.drawImageRect(rig.atlas, src, dst, paint);
    }

    const jaw = {
      Viseme.ah: 1.0,
      Viseme.ee: .35,
      Viseme.oh: .72,
      Viseme.oo: .32,
      Viseme.ltd: .5,
      Viseme.fv: .16,
      Viseme.sz: .18,
    };
    final opening = ui.lerpDouble(
      jaw[mouth.from] ?? 0,
      jaw[mouth.to] ?? 0,
      mouth.mix,
    )!;
    layer('jawOpen', opening);
    layer('cheekLift', (pose.cheek + opening * .19).clamp(0.0, 1.0));
    layer('browRaise', (pose.brow + opening * .15).clamp(0.0, 1.0));
    if (mouth.from != Viseme.rest && mouth.mix < 1) {
      layer(mouth.from.name.toUpperCase(), 1);
    }
    layer(mouth.to.name.toUpperCase(), mouth.mix);
    for (final start in [1.08, 5.6, 9.3, 14.05]) {
      final dt = seconds - start;
      if (dt >= 0 && dt < .18) {
        layer(
          'blink',
          (dt < .065 ? dt / .065 : (.18 - dt) / .115) *
              (pose.motion / .45).clamp(0.0, 1.0),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Face old) =>
      old.seconds != seconds ||
      old.pose != pose ||
      old.mouth != mouth ||
      old.rig != rig;
}
