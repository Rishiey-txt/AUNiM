import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// AUNiM mark: a clear voice signal that remains legible at small sizes.
class AunimLogo extends StatelessWidget {
  const AunimLogo({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Image.asset(
          'assets/images/aunim_mark.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22, this.tagline});
  final double size;
  final String? tagline;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      AunimLogo(size: size * 1.5),
      SizedBox(width: size * 0.4),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('AUNiM',
            style: TextStyle(
                fontFamily: 'Nunito', fontSize: size, fontWeight: FontWeight.w800, color: AppColors.orange, height: 1.1)),
        if (tagline != null)
          Text(tagline!, style: TextStyle(fontSize: size * 0.5, color: context.inkSoft, fontFamily: 'Nunito')),
      ]),
    ]);
  }
}

enum AvatarState { idle, listening, thinking, speaking, offline }

/// Companion avatar with functional states only (T4.10): idle, listening, thinking, speaking, offline.
class CompanionAvatar extends StatefulWidget {
  const CompanionAvatar({super.key, required this.state, this.size = 180});
  final AvatarState state;
  final double size;

  @override
  State<CompanionAvatar> createState() => _CompanionAvatarState();
}

class _CompanionAvatarState extends State<CompanionAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'AUNiM ${widget.state.name}',
      child: SizedBox.square(
        dimension: widget.size * 1.35,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _AvatarPainter(widget.state, _c.value)),
        ),
      ),
    );
  }
}

class _AvatarPainter extends CustomPainter {
  _AvatarPainter(this.state, this.t);
  final AvatarState state;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final base = size.width / 2.7;
    final offline = state == AvatarState.offline;
    // Halo rings: pulse while listening, soft glow otherwise.
    final rings = state == AvatarState.listening ? 3 : 1;
    for (var i = 0; i < rings; i++) {
      final p = state == AvatarState.listening ? ((t + i / rings) % 1.0) : 0.5 + 0.5 * math.sin(t * 2 * math.pi);
      final rr = base * (1.05 + (state == AvatarState.listening ? p * 0.3 : p * 0.06));
      canvas.drawCircle(
          c,
          rr,
          Paint()
            ..color = (offline ? Colors.grey : AppColors.orange)
                .withValues(alpha: state == AvatarState.listening ? (1 - p) * 0.35 : 0.12));
    }
    final breathe = state == AvatarState.idle ? 1 + 0.02 * math.sin(t * 2 * math.pi) : 1.0;
    final r = base * breathe;
    final faceRect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = (offline
                  ? const LinearGradient(colors: [Color(0xFFBDB3AB), Color(0xFF9C928A)])
                  : AppColors.gradient)
              .createShader(faceRect));
    canvas.drawCircle(c, r * 0.78, Paint()..color = Colors.white.withValues(alpha: 0.18));
    final eye = Paint()..color = Colors.white;
    final ey = c.dy - r * 0.18;
    if (offline || (state == AvatarState.idle && (t * 5) % 5 > 4.85)) {
      final s = Paint()
        ..color = Colors.white
        ..strokeWidth = r * 0.07
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(c.dx - r * 0.42, ey), Offset(c.dx - r * 0.2, ey), s);
      canvas.drawLine(Offset(c.dx + r * 0.2, ey), Offset(c.dx + r * 0.42, ey), s);
    } else {
      final look = state == AvatarState.thinking ? r * 0.06 * math.sin(t * 2 * math.pi) : 0.0;
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx - r * 0.31 + look, ey), width: r * 0.17, height: r * 0.24), eye);
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx + r * 0.31 + look, ey), width: r * 0.17, height: r * 0.24), eye);
    }
    // Cheeks.
    final cheek = Paint()..color = const Color(0xFFFFC7A8).withValues(alpha: offline ? 0.2 : 0.55);
    canvas.drawCircle(Offset(c.dx - r * 0.5, c.dy + r * 0.12), r * 0.11, cheek);
    canvas.drawCircle(Offset(c.dx + r * 0.5, c.dy + r * 0.12), r * 0.11, cheek);
    // Mouth.
    final mouth = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * 0.07
      ..strokeCap = StrokeCap.round;
    if (state == AvatarState.speaking) {
      final open = 0.12 + 0.12 * (0.5 + 0.5 * math.sin(t * 2 * math.pi * 3));
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.3), width: r * 0.42, height: r * open * 2),
          Paint()..color = Colors.white);
    } else {
      canvas.drawArc(Rect.fromCenter(center: Offset(c.dx, c.dy + r * 0.18), width: r * 0.62, height: r * 0.42), 0.2,
          math.pi - 0.4, false, mouth);
    }
    if (state == AvatarState.thinking) {
      for (var i = 0; i < 3; i++) {
        final a = (0.4 + 0.6 * ((math.sin((t * 2 * math.pi) - i * 0.9) + 1) / 2));
        canvas.drawCircle(Offset(c.dx + r * 0.75 + i * r * 0.22, c.dy - r * 0.95 - i * r * 0.12), r * (0.06 + i * 0.02),
            Paint()..color = AppColors.orange.withValues(alpha: a));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarPainter old) => old.t != t || old.state != state;
}
