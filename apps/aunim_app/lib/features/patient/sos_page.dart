import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/device_service.dart';
import 'common.dart';

/// SOS (reference 20, T6.1/T6.3): hold-to-confirm (or tap-then-confirm), immediate local alarm, and a status line that
/// only ever reports what the server has confirmed (INV-09).
class SosPage extends StatefulWidget {
  const SosPage({super.key, this.autoStart = false});
  final bool autoStart;

  @override
  State<SosPage> createState() => _SosPageState();
}

class _SosPageState extends State<SosPage> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _raise();
    });
  String _mode = 'hold';
  bool _armed = false;
  String? _eventId;
  Json _status = {};
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    loadPatient(DeviceService.instance.db).then((p) {
      final policy = (p['sos_policy'] as Map?) ?? {};
      if (mounted) setState(() => _mode = (policy['confirm_mode'] ?? 'hold') as String);
      _hold.duration = Duration(milliseconds: (policy['hold_ms'] ?? 1500) as int);
    });
    DeviceService.instance.db.latestSos().then((row) {
      // Re-open an SOS raised in the last 30 minutes instead of starting a second one.
      if (row != null && DateTime.now().millisecondsSinceEpoch - (row['created_at'] as int) < 30 * 60000 &&
          row['status'] != 'resolved' && mounted) {
        _eventId = row['event_id'] as String;
        _startPolling();
      }
    });
  }

  @override
  void dispose() {
    _hold.dispose();
    _poll?.cancel();
    AudioService.instance.stopAlarm();
    super.dispose();
  }

  Future<void> _raise() async {
    if (_eventId != null) return;
    final id = await DeviceService.instance.raiseSos();
    setState(() {
      _eventId = id;
      _status = {'status': 'local_only'};
    });
    _startPolling();
  }

  void _startPolling() {
    _refresh();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_eventId == null) return;
    final s = await DeviceService.instance.sosStatus(_eventId!);
    if (!mounted) return;
    setState(() => _status = s);
    if (s['status'] == 'acknowledged' || s['status'] == 'resolved') AudioService.instance.stopAlarm();
  }

  String _line(L10n t) {
    final s = _status['status'] as String? ?? 'local_only';
    final offline = _status['offline'] == true || !DeviceService.instance.online;
    if (s == 'acknowledged' || s == 'resolved') return t.sosComing((_status['acknowledged_by_name'] ?? '') as String);
    if (s == 'delivered') return t.sosSentTo(((_status['delivered_to'] as List?) ?? []).join(', '));
    if (_status['no_caregivers'] == true) return t.sosNoCaregivers;
    if (s == 'sent') return t.sosSentWaiting;
    if (s == 'failed') return t.sosFailed;
    if (offline) return t.sosNoNetwork;
    if (s == 'queued') return t.sosSending;
    return t.sosSaved;
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final active = _eventId != null;
    final s = _status['status'] as String? ?? 'local_only';
    final good = s == 'delivered' || s == 'acknowledged' || s == 'resolved';
    return Scaffold(
      backgroundColor: active ? AppColors.redSoft : AppColors.cream,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TextButton.icon(
                onPressed: () => context.canPop() ? context.pop() : context.go('/p/home'),
                icon: const Icon(Icons.close_rounded, size: 32),
                label: Text(t.close, style: context.text.titleLarge),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: MaxWidth(
                  max: 560,
                  child: Column(children: [
                    if (!active) ...[
                      GestureDetector(
                        onTapDown: _mode == 'hold' ? (_) => _hold.forward(from: 0) : null,
                        onTapUp: _mode == 'hold' ? (_) => _hold.isCompleted ? null : _hold.reverse() : null,
                        onTapCancel: _mode == 'hold' ? () => _hold.isCompleted ? null : _hold.reverse() : null,
                        onTap: _mode == 'tap'
                            ? () {
                                if (_armed) {
                                  _raise();
                                } else {
                                  setState(() => _armed = true);
                                }
                              }
                            : null,
                        child: AnimatedBuilder(
                          animation: _hold,
                          builder: (_, _) => Stack(alignment: Alignment.center, children: [
                            SizedBox(
                              width: 260,
                              height: 260,
                              child: CircularProgressIndicator(value: _hold.value, strokeWidth: 14, color: AppColors.red,
                                  backgroundColor: AppColors.red.withValues(alpha: 0.15)),
                            ),
                            Container(
                              width: 220,
                              height: 220,
                              decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.red),
                              child: const Center(
                                  child: Text('SOS', style: TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w900))),
                            ),
                          ]),
                        ),
                      ),
                      const SizedBox(height: 26),
                      Text(_mode == 'hold' ? t.sosHold : (_armed ? t.sosTapConfirm : t.sos),
                          style: context.text.headlineMedium, textAlign: TextAlign.center),
                    ] else ...[
                      Icon(good ? Icons.check_circle_rounded : Icons.sos_rounded, size: 120, color: good ? AppColors.green : AppColors.red),
                      const SizedBox(height: 18),
                      Text(t.sosCalling, style: context.text.displayMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      AppCard(
                        padding: const EdgeInsets.all(20),
                        child: Row(children: [
                          if (!good) const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3, color: AppColors.red)),
                          if (!good) const SizedBox(width: 16),
                          Expanded(child: Text(_line(t), style: context.text.headlineSmall)),
                        ]),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
