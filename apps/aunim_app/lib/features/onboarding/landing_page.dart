import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';

class LandingPage extends ConsumerWidget {
  const LandingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revoked = ref.watch(sessionProvider.select((s) => s.revokedNotice));
    final wide = context.width >= 860;
    final hero = Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'An AI Companion for\n'),
            TextSpan(text: 'Brighter Days', style: TextStyle(color: AppColors.orange, fontSize: wide ? 46 : 36)),
          ]),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: context.text.displayMedium?.copyWith(fontSize: wide ? 46 : 34, height: 1.15),
        ),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            'Voice-first, multilingual support for people living with dementia and their caregivers — '
            'reminders that really ring, memories that stay close, and help one touch away.',
            textAlign: wide ? TextAlign.start : TextAlign.center,
            style: context.text.bodyLarge?.copyWith(color: context.inkSoft),
          ),
        ),
        const SizedBox(height: 26),
        Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
          FilledButton(onPressed: () => context.go('/role'), child: const Text('Get Started')),
          OutlinedButton(onPressed: () => _about(context), child: const Text('Learn More')),
        ]),
        const SizedBox(height: 22),
        Text('தமிழ்  |  English  |  Thanglish', style: context.text.labelMedium?.copyWith(color: context.inkSoft)),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [Color(0xFFFFF8F1), Color(0xFFFFEBDC)], begin: Alignment.topLeft, end: Alignment.bottomRight),
          ),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
              child: Row(children: [
                const Wordmark(size: 22),
                const Spacer(),
                if (wide) ...[
                  for (final t in ['Voice', 'Memories', 'Reminders', 'Care'])
                    Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(t, style: context.text.labelLarge?.copyWith(color: context.inkSoft))),
                  const SizedBox(width: 10),
                ],
                IconButton(
                  tooltip: 'Server address',
                  icon: const Icon(Icons.dns_outlined),
                  onPressed: () => showServerSheet(context),
                ),
              ]),
            ),
            if (revoked)
              Padding(
                padding: const EdgeInsets.all(12),
                child: AppCard(
                  color: AppColors.amberSoft,
                  child: Row(children: [
                    const Icon(Icons.link_off, color: AppColors.amber),
                    const SizedBox(width: 10),
                    const Expanded(
                        child: Text('This device was disconnected by a caregiver. Its local patient data has been erased.')),
                    TextButton(
                        onPressed: () => ref.read(sessionProvider.notifier).clearRevokedNotice(), child: const Text('OK')),
                  ]),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: MaxWidth(
                  max: 1100,
                  child: wide
                      ? Row(children: [
                          Expanded(child: hero),
                          const SizedBox(width: 30),
                          const Expanded(child: _HeroArt(size: 420)),
                        ])
                      : Column(children: [const _HeroArt(size: 260), const SizedBox(height: 20), hero]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  void _about(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('What AUNiM does', style: c.text.headlineSmall),
          const SizedBox(height: 14),
          for (final (icon, title, body) in [
            (Icons.mic_rounded, 'Talks in Tamil, English and Thanglish',
                'Answers only from information your family has recorded — it says "I don\'t know" instead of guessing.'),
            (Icons.alarm_on_rounded, 'Reminders that really ring',
                'Scheduled on the device itself, so they work with the app closed, offline and after a restart.'),
            (Icons.photo_library_rounded, 'Family memories',
                'Photos, stories and recorded voices, curated by caregivers and available offline.'),
            (Icons.sos_rounded, 'Honest SOS', 'Shows "sent" only when a caregiver\'s phone has actually received it.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconBadge(icon),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: c.text.titleMedium),
                    Text(body, style: c.text.bodyMedium?.copyWith(color: c.inkSoft)),
                  ]),
                ),
              ]),
            ),
          Text('AUNiM is a companion and care-coordination tool. It does not diagnose or give medical advice.',
              style: c.text.bodySmall),
        ]),
      ),
    );
  }
}

Future<void> showServerSheet(BuildContext context) async {
  final ctrl = TextEditingController(text: AppConfig.serverSync);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(c).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('AUNiM server', style: c.text.titleLarge),
        const SizedBox(height: 6),
        Text('Phones and tablets on the same Wi-Fi use the computer\'s address, e.g. http://192.168.1.20:8000',
            style: c.text.bodySmall),
        const SizedBox(height: 14),
        TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Server URL'), keyboardType: TextInputType.url),
        const SizedBox(height: 14),
        Row(children: [
          TextButton(onPressed: () => ctrl.text = AppConfig.defaultServer(), child: const Text('Reset')),
          const Spacer(),
          FilledButton(
            onPressed: () async {
              await AppConfig.setServer(ctrl.text);
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Save'),
          ),
        ]),
      ]),
    ),
  );
}

/// Warm illustrative hero (drawn, not photographic): sun, companion and two figures sharing a moment.
class _HeroArt extends StatelessWidget {
  const _HeroArt({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(child: CustomPaint(painter: _HeroPainter())),
        Positioned(bottom: size * 0.08, child: CompanionAvatar(state: AvatarState.idle, size: size * 0.32)),
      ]),
    );
  }
}

class _HeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = Offset(w / 2, h * 0.42);
    canvas.drawCircle(c, h * 0.42, Paint()..color = const Color(0xFFFFE1C7));
    canvas.drawCircle(c, h * 0.3, Paint()..color = const Color(0xFFFFD2AE));
    final sun = Paint()..color = const Color(0xFFFFB46B);
    canvas.drawCircle(Offset(w / 2 + h * 0.24, h * 0.16), h * 0.06, sun);
    final ray = Paint()
      ..color = const Color(0xFFFFB46B)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final o = Offset(w / 2 + h * 0.24, h * 0.16);
      canvas.drawLine(o + Offset(math.cos(a), math.sin(a)) * h * 0.085, o + Offset(math.cos(a), math.sin(a)) * h * 0.11, ray);
    }
    void person(Offset base, double s, Color body, Color head) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: base, width: s * 0.9, height: s * 1.1), Radius.circular(s * 0.45)),
          Paint()..color = body);
      canvas.drawCircle(base.translate(0, -s * 0.8), s * 0.32, Paint()..color = head);
    }

    person(Offset(w / 2 - h * 0.2, h * 0.5), h * 0.2, const Color(0xFFF26A21), const Color(0xFF8A5A44));
    person(Offset(w / 2 + h * 0.2, h * 0.53), h * 0.17, const Color(0xFF3D7BEA), const Color(0xFF6B4535));
    final heart = Path();
    final hx = w / 2, hy = h * 0.3, s = h * 0.05;
    heart.moveTo(hx, hy + s);
    heart.cubicTo(hx - s * 1.6, hy - s * 0.2, hx - s * 0.6, hy - s * 1.2, hx, hy - s * 0.3);
    heart.cubicTo(hx + s * 0.6, hy - s * 1.2, hx + s * 1.6, hy - s * 0.2, hx, hy + s);
    canvas.drawPath(heart, Paint()..color = AppColors.red.withValues(alpha: 0.85));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
