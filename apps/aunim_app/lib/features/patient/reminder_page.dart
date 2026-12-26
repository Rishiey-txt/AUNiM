import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/local_db.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/device_service.dart';
import 'common.dart';

/// Full-screen reminder takeover (D6, T2.6): one sentence, spoken prompt repeated, two huge buttons.
/// Medication: after OK -> "Did you take it?" Yes / No, and a quiet "Not sure" that keeps `acknowledged` only (INV-03).
class ReminderPage extends ConsumerStatefulWidget {
  const ReminderPage({super.key, required this.occurrenceId});
  final String occurrenceId;

  @override
  ConsumerState<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends ConsumerState<ReminderPage> {
  LocalOccurrence? _o;
  bool _asking = false;
  Timer? _repeat;
  int _spoken = 0;

  @override
  void initState() {
    super.initState();
    DeviceService.instance.showingReminder = widget.occurrenceId;
    _load();
  }

  @override
  void dispose() {
    _repeat?.cancel();
    AudioService.instance.stopOutput();
    if (DeviceService.instance.showingReminder == widget.occurrenceId) {
      DeviceService.instance.showingReminder = null;
    }
    super.dispose();
  }

  Future<void> _load() async {
    final o = await DeviceService.instance.db.occurrence(widget.occurrenceId);
    if (!mounted) return;
    setState(() => _o = o);
    if (o == null || o.resolved) return;
    await AudioService.instance.chime();
    _speak();
    _repeat = Timer.periodic(const Duration(seconds: 25), (_) {
      if (_spoken < 3) _speak(); // repeat up to N times (D6)
    });
  }

  String _sentence(L10n t) {
    final o = _o!;
    if (o.isMedication) {
      return [
        t.reminderMedicine,
        o.title,
        o.data['dosage_text'],
        o.data['instructions_text'],
      ].whereType<String>().join('. ');
    }
    return t.reminderRoutine(o.title);
  }

  Future<void> _speak() async {
    if (!mounted || _o == null) return;
    _spoken++;
    final t = L10n.of(context);
    final text = _asking ? t.didYouTakeIt : _sentence(t);
    final locale = Localizations.localeOf(context).languageCode == 'ta'
        ? 'ta-IN'
        : 'en-IN';
    await AudioService.instance.speakDevice(text, locale);
  }

  void _close() {
    _repeat?.cancel();
    AudioService.instance.stopOutput();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/p/home');
    }
  }

  Future<void> _ok() async {
    await DeviceService.instance.acknowledge(_o!.id);
    if (_o!.isMedication) {
      setState(() {
        _asking = true;
        _spoken = 0;
      });
      _speak();
    } else {
      await DeviceService.instance.complete(_o!.id);
      _close();
    }
  }

  Future<void> _later() async {
    final ok = await DeviceService.instance.snooze(_o!.id);
    if (!ok && mounted) {
      return; // limit reached: the Later button is hidden below
    }
    _close();
  }

  Future<void> _report(bool? taken) async {
    if (taken != null) await DeviceService.instance.report(_o!.id, taken);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final o = _o;
    if (o == null) return const Scaffold(body: LoadingView());
    final canSnooze = o.snoozes < o.maxSnoozes;
    final big = context.text.headlineLarge?.copyWith(
      color: Colors.white,
      fontSize: 30 * (context.width < 400 ? 0.9 : 1.0),
    );
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.cream,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: MaxWidth(
                max: 620,
                child: Column(
                  children: [
                    const Align(
                      alignment: Alignment.centerRight,
                      child: PatientSosShortcut(),
                    ),
                    IconBadge(occIcon(o), color: occColor(o), size: 130),
                    const SizedBox(height: 22),
                    Text(
                      _asking
                          ? t.didYouTakeIt
                          : (o.isMedication
                                ? t.reminderMedicine
                                : t.reminderRoutine(o.title)),
                      style: context.text.displayMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      occLocalTime(o),
                      style: context.text.headlineSmall?.copyWith(
                        color: AppColors.orangeDeep,
                      ),
                    ),
                    if (o.isMedication) ...[
                      const SizedBox(height: 14),
                      AppCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text(
                              o.title,
                              style: context.text.headlineMedium,
                              textAlign: TextAlign.center,
                            ),
                            if (o.data['dosage_text'] != null)
                              Text(
                                o.data['dosage_text'] as String,
                                style: context.text.headlineSmall,
                                textAlign: TextAlign.center,
                              ),
                            if (o.data['instructions_text'] != null)
                              Text(
                                o.data['instructions_text'] as String,
                                style: context.text.titleLarge?.copyWith(
                                  color: context.inkSoft,
                                ),
                                textAlign: TextAlign.center,
                              ),
                          ],
                        ),
                      ),
                    ],
                    for (final s in ((o.data['steps'] as List?) ?? []))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '• ${(s as Map)['text']}',
                          style: context.text.titleLarge,
                        ),
                      ),
                    const SizedBox(height: 30),
                    if (o.resolved && !_asking)
                      FilledButton(onPressed: _close, child: Text(t.close))
                    else if (!_asking) ...[
                      _Huge(
                        label: t.reminderOk,
                        color: AppColors.green,
                        style: big,
                        onTap: _ok,
                      ),
                      if (canSnooze) ...[
                        const SizedBox(height: 14),
                        _Huge(
                          label: t.reminderLater,
                          color: AppColors.amber,
                          style: big,
                          onTap: _later,
                        ),
                      ],
                    ] else ...[
                      _Huge(
                        label: t.yes,
                        color: AppColors.green,
                        style: big,
                        onTap: () => _report(true),
                      ),
                      const SizedBox(height: 14),
                      _Huge(
                        label: t.no,
                        color: AppColors.amber,
                        style: big,
                        onTap: () => _report(false),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                        onPressed: () => _report(null),
                        child: Text(t.notSure, style: context.text.titleLarge),
                      ),
                    ],
                    const SizedBox(height: 18),
                    TextButton.icon(
                      onPressed: () {
                        _repeat?.cancel();
                        AudioService.instance.stopOutput();
                        context.push(
                          '/p/reminder-talk/${o.id}?stage=${_asking ? 'report' : 'ack'}',
                        );
                      },
                      icon: const Icon(Icons.mic_rounded, size: 28),
                      label: Text(
                        t.talkToAunim,
                        style: context.text.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Huge extends StatelessWidget {
  const _Huge({
    required this.label,
    required this.color,
    required this.onTap,
    this.style,
  });
  final String label;
  final Color color;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 96,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      onPressed: onTap,
      child: Text(label, style: style),
    ),
  );
}
