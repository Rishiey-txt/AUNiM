import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';

/// Device management (reference 18): pairing codes, last-seen/sync, reminder health (T2.10), revocation.
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key, required this.patient});
  final Json patient;

  static const _problemText = {
    'notifications_off': 'Notifications are turned off',
    'exact_alarms_off': 'Exact alarms not allowed — reminders may be late',
    'full_screen_off': 'Full-screen reminders not allowed',
    'battery_optimised':
        'Battery optimisation may stop reminders — exempt AUNiM',
    'not_synced_24h': 'Has not synced for over 24 hours',
    'clock_skew': 'Device clock is off by more than 2 minutes',
    'web_reminders_only_while_open':
        'Browser: reminders ring only while AUNiM is open',
    'ios_no_full_screen':
        'iPhone/iPad: reminders show as notifications, not full screen',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/devices');
    return CgPage(
      title: 'Devices',
      subtitle: 'Phones, tablets and computers running AUNiM in patient mode',
      showHeader: false,
      actions: [
        if (canWrite(patient))
          FilledButton.icon(
            onPressed: () => _pair(context, ref),
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Pair a device'),
          ),
      ],
      child: ref
          .watch(apiGet(path))
          .when(
            loading: () => const LoadingView(),
            error: (e, _) =>
                ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
            data: (d) {
              final list = (d as List).cast<Json>();
              if (list.isEmpty) {
                return EmptyView(
                  icon: Icons.tablet_android_outlined,
                  title: 'No devices paired',
                  body: 'Install AUNiM on the patient\'s phone or tablet, choose "Patient", and enter a pairing code from here.',
                  action: canWrite(patient)
                      ? FilledButton(
                          onPressed: () => _pair(context, ref),
                          child: const Text('Get a pairing code'),
                        )
                      : null,
                );
              }
              final active = list.where((dv) => dv['revoked'] != true).toList();
              final removed = list
                  .where((dv) => dv['revoked'] == true)
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (active.isEmpty)
                    Text(
                      'No devices are paired right now.',
                      style: context.text.bodyMedium,
                    ),
                  for (final dv in active)
                    _DeviceCard(
                      device: dv,
                      patient: patient,
                      problems: _problemText,
                    ),
                  if (removed.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        'Removed devices (${removed.length})',
                        style: context.text.titleSmall,
                      ),
                      children: [
                        for (final dv in removed)
                          _DeviceCard(
                            device: dv,
                            patient: patient,
                            problems: _problemText,
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
    );
  }

  Future<void> _pair(BuildContext context, WidgetRef ref) async {
    final r = await guard(
      context,
      () => Api.instance.post(pp(patient, '/devices/pairing-codes')),
    ) as Json?;
    if (r == null || !context.mounted) return;
    final code = r['code'] as String;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Pairing code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'On the patient\'s device: open AUNiM → Patient → enter this code.',
              style: c.text.bodyMedium,
            ),
            const SizedBox(height: 18),
            SelectableText(
              '${code.substring(0, 4)} ${code.substring(4)}',
              style: c.text.displayMedium?.copyWith(
                letterSpacing: 6,
                color: AppColors.orange,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Valid for 10 minutes, one device only.',
              style: c.text.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              ref.invalidate(apiGet(pp(patient, '/devices')));
            },
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends ConsumerWidget {
  const _DeviceCard({
    required this.device,
    required this.patient,
    required this.problems,
  });
  final Json device;
  final Json patient;
  final Map<String, String> problems;

  IconData get _icon => switch (device['platform']) {
    'android' || 'ios' => Icons.smartphone_rounded,
    'bedside' => Icons.speaker_rounded,
    'web' => Icons.language_rounded,
    _ => Icons.computer_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = device['reminder_health'] as Json;
    final level = health['level'] as String;
    final (label, color) = switch (level) {
      'ok' => ('Reminders healthy', AppColors.green),
      'warning' => ('Check settings', AppColors.amber),
      'critical' => ('Reminders at risk', AppColors.red),
      _ => ('Waiting for first report', Colors.grey),
    };
    final revoked = device['revoked'] == true;
    final details = (health['details'] as Map?) ?? {};
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconBadge(
                  _icon,
                  size: 48,
                  color: revoked ? Colors.grey : AppColors.orange,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device['name'] as String,
                        style: context.text.titleMedium,
                      ),
                      Text(
                        '${device['platform']}${device['app_version'] != null ? ' · v${device['app_version']}' : ''}',
                        style: context.text.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 10,
                            color: revoked
                                ? Colors.grey
                                : (device['online'] == true
                                      ? AppColors.green
                                      : context.inkSoft),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            revoked
                                ? 'Removed'
                                : device['online'] == true
                                ? 'Online'
                                : 'Last seen ${device['last_seen_at'] == null ? 'never' : relativeTime(parseUtc(device['last_seen_at'] as String))}',
                            style: context.text.labelMedium,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!revoked) StatusChip(label, color: color),
              ],
            ),
            if (!revoked) ...[
              const Divider(height: 24),
              _row(
                context,
                Icons.sync_rounded,
                'Last synced',
                device['last_sync_at'] == null
                    ? 'Never'
                    : relativeTime(parseUtc(device['last_sync_at'] as String)),
              ),
              _row(
                context,
                Icons.alarm_on_rounded,
                'Reminders registered with the OS',
                '${details['pending_os_notifications'] ?? '—'}',
              ),
              _row(
                context,
                Icons.schedule_rounded,
                'Clock offset',
                device['clock_offset_ms'] == null
                    ? '—'
                    : '${((device['clock_offset_ms'] as int) / 1000).toStringAsFixed(1)} s',
              ),
              for (final p in (health['problems'] as List).cast<String>())
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, size: 18, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          problems[p] ?? p,
                          style: context.text.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              if (isAdmin(patient))
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.link_off, color: AppColors.red),
                    label: const Text(
                      'Disconnect device',
                      style: TextStyle(color: AppColors.red),
                    ),
                    onPressed: () async {
                      if (!await confirm(
                        context,
                        'Disconnect ${device['name']}?',
                        'It stops working at once and erases its local patient data the next time it connects.',
                        danger: true,
                      )) {
                        return;
                      }
                      if (!context.mounted) return;
                      await guard(
                        context,
                        () => Api.instance.post(
                          pp(patient, '/devices/${device['id']}/revoke'),
                        ),
                      );
                      ref.invalidate(apiGet(pp(patient, '/devices')));
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String k, String v) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Icon(icon, size: 18, color: context.inkSoft),
            const SizedBox(width: 8),
            Expanded(child: Text(k, style: context.text.bodyMedium)),
            Text(v, style: context.text.labelMedium),
          ],
        ),
      );
}
