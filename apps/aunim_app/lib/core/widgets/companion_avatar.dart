import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/avatar_speech.dart';

enum AvatarState { idle, listening, thinking, speaking, reassuring, offline }

// Decode once and share the reference-inspired expression sheet.
final _animeSheet = () async {
  final data = await rootBundle.load('assets/companion/anime_sheet.png');
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}();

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
        child: FutureBuilder<ui.Image>(
          future: _animeSheet,
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            return AnimatedBuilder(
              animation: Listenable.merge([_clock, _transition, widget.mouth]),
              builder: (_, _) => CustomPaint(
                painter: _Face(
                  snapshot.data!,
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

/// Keep the portrait stationary and animate only registered facial regions.
class _Face extends CustomPainter {
  _Face(this.sheet, this.pose, this.seconds, this.mouth);
  final ui.Image sheet;
  final _Expression pose;
  final double seconds;
  final MouthPose mouth;

  int _column(Viseme shape) => switch (shape) {
    Viseme.rest || Viseme.mbp || Viseme.fv || Viseme.sz => 0,
    Viseme.oo || Viseme.oh => 2,
    _ => 1,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final edge = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - edge) / 2, (size.height - edge) / 2);
    canvas.scale(edge / 512);
    final breath = math.sin(seconds * math.pi / 2) * pose.motion;
    canvas.translate(272, 499);
    canvas.rotate(pose.roll * .35 + .002 * breath);
    canvas.scale(1.0, 1 + .0015 * breath);
    canvas.translate(-272, -499);
    final paint = Paint()..filterQuality = FilterQuality.high;
    canvas.drawImageRect(
      sheet,
      const Rect.fromLTWH(0, 0, 512, 512),
      const Rect.fromLTWH(0, 0, 512, 512),
      paint,
    );
    // Each generated pose has a slightly different horizontal registration.
    const centers = [272.0, 771.0, 1273.0];
    void mouthLayer(Viseme shape, double alpha) {
      if (alpha <= 0) return;
      final col = _column(shape);
      if (col == 0) return;
      canvas.drawImageRect(
        sheet,
        Rect.fromCenter(
          center: Offset(centers[col], 216),
          width: 70,
          height: 45,
        ),
        const Rect.fromLTWH(237, 193.5, 70, 45),
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = Colors.white.withValues(alpha: alpha),
      );
    }

    // Base is closed-mouth. Overlay speech poses without moving hair or coat.
    mouthLayer(mouth.from, 1);
    mouthLayer(mouth.to, mouth.mix);
    // Fade back to the resting mouth when closing from an open pose.
    if (_column(mouth.to) == 0 && _column(mouth.from) != 0) {
      canvas.drawImageRect(
        sheet,
        const Rect.fromLTWH(237, 193.5, 70, 45),
        const Rect.fromLTWH(237, 193.5, 70, 45),
        Paint()
          ..filterQuality = FilterQuality.high
          ..color = Colors.white.withValues(alpha: mouth.mix),
      );
    }
    for (final start in [1.08, 5.6, 9.3, 14.05]) {
      final dt = seconds - start;
      if (dt >= 0 && dt < .18) {
        final blink = dt < .065 ? dt / .065 : (.18 - dt) / .115;
        canvas.drawImageRect(
          sheet,
          const Rect.fromLTWH(209, 653, 126, 39),
          const Rect.fromLTWH(209, 141, 126, 39),
          Paint()
            ..filterQuality = FilterQuality.high
            ..color = Colors.white.withValues(alpha: blink),
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Face old) =>
      old.seconds != seconds || old.pose != pose || old.mouth != mouth;
}
