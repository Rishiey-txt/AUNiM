import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import '../../services/caregiver_inbox.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// SOS inbox and caregiver alerts with full delivery history (T6.3).
class AlertsPage extends ConsumerWidget {
  const AlertsPage({super.key, required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sosPath = pp(patient, '/sos-events');
    return DefaultTabController(
      length: 2,
      child: CgPage(
        title: 'Alerts',
        showHeader: false,
        scroll: false,
        actions: [
          OutlinedButton(
            onPressed: () => CaregiverInbox.instance.markRead(
              CaregiverInbox.instance.items
                  .where((n) => n['read_at'] == null)
                  .map((n) => n['id'] as String)
                  .toList(),
            ),
            child: const Text('Mark all read'),
          ),
        ],
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Inbox'),
                  Tab(text: 'SOS history'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  ListenableBuilder(
                    listenable: CaregiverInbox.instance,
                    builder: (context, _) {
                      final items = CaregiverInbox.instance.items;
                      if (items.isEmpty)
                        return const EmptyView(
                          icon: Icons.notifications_none,
                          title: 'No alerts',
                        );
                      return ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          for (final n in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                color: n['read_at'] == null
                                    ? (n['kind'] == 'sos'
                                          ? AppColors.redSoft
                                          : context.tint)
                                    : null,
                                onTap: () => CaregiverInbox.instance.markRead([
                                  n['id'] as String,
                                ]),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    IconBadge(
                                      switch (n['kind']) {
                                        'sos' => Icons.sos_rounded,
                                        'request' => Icons.front_hand_rounded,
                                        _ => Icons.alarm_rounded,
                                      },
                                      color: n['kind'] == 'sos'
                                          ? AppColors.red
                                          : AppColors.orange,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            n['title'] as String,
                                            style: context.text.titleSmall,
                                          ),
                                          Text(
                                            n['body'] as String,
                                            style: context.text.bodyMedium,
                                          ),
                                          Text(
                                            relativeTime(
                                              parseUtc(
                                                n['created_at'] as String,
                                              ),
                                            ),
                                            style: context.text.labelSmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  ref
                      .watch(apiGet(sosPath))
                      .when(
                        loading: () => const LoadingView(),
                        error: (e, _) => ErrorView(
                          e,
                          onRetry: () => ref.invalidate(apiGet(sosPath)),
                        ),
                        data: (d) {
                          final list = (d as List).cast<Json>();
                          if (list.isEmpty)
                            return const EmptyView(
                              icon: Icons.sos_outlined,
                              title: 'No SOS events',
                            );
                          return ListView(
                            padding: const EdgeInsets.all(20),
                            children: [
                              for (final e in list)
                                _SosCard(
                                  event: e,
                                  patient: patient,
                                  onChanged: () =>
                                      ref.invalidate(apiGet(sosPath)),
                                ),
                            ],
                          );
                        },
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SosCard extends StatelessWidget {
  const _SosCard({
    required this.event,
    required this.patient,
    required this.onChanged,
  });
  final Json event;
  final Json patient;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final status = event['status'] as String;
    final open = status != 'acknowledged' && status != 'resolved';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: open ? AppColors.redSoft : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const IconBadge(
                  Icons.sos_rounded,
                  color: AppColors.red,
                  size: 44,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SOS · ${dateTimeShort(parseUtc(event['created_at_utc'] as String).toLocal())}',
                        style: context.text.titleSmall,
                      ),
                      Text(
                        'Trigger: ${event['trigger']}${event['clock_confidence'] == 'low' ? ' · device clock uncertain' : ''}',
                        style: context.text.labelSmall,
                      ),
                    ],
                  ),
                ),
                statusChip(status),
              ],
            ),
            const SizedBox(height: 10),
            for (final a in (event['attempts'] as List).cast<Json>())
              Text(
                '• ${a['channel']} → ${a['recipient'] ?? '?'}: ${a['status']}'
                '${a['delivered_at'] != null ? ' at ${hm(parseUtc(a['delivered_at'] as String).toLocal())}' : ''}'
                '${a['error'] != null ? ' (${a['error']})' : ''}',
                style: context.text.bodySmall,
              ),
            if (event['acknowledged_by_name'] != null)
              Text(
                'Acknowledged by ${event['acknowledged_by_name']}',
                style: context.text.bodySmall,
              ),
            if (event['resolution_note'] != null)
              Text(
                'Note: ${event['resolution_note']}',
                style: context.text.bodySmall,
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (open)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.red,
                    ),
                    onPressed: () async {
                      await guard(
                        context,
                        () => Api.instance.post(
                          pp(patient, '/sos-events/${event['id']}/acknowledge'),
                        ),
                      );
                      onChanged();
                      await CaregiverInbox.instance.poll();
                    },
                    child: const Text('I\'m responding'),
                  ),
                if (status != 'resolved') ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final note = TextEditingController();
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Resolve SOS'),
                          content: TextField(
                            controller: note,
                            decoration: const InputDecoration(
                              labelText: 'What happened? (optional)',
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Resolve'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !context.mounted) return;
                      await guard(
                        context,
                        () => Api.instance.post(
                          pp(patient, '/sos-events/${event['id']}/resolve'),
                          {
                            'note': note.text.trim().isEmpty
                                ? null
                                : note.text.trim(),
                          },
                        ),
                      );
                      onChanged();
                      await CaregiverInbox.instance.poll();
                    },
                    child: const Text('Resolve'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
