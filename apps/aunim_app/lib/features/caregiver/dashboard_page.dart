import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key, required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider.select((s) => s.caregiver));
    final dash = ref.watch(apiGet(pp(patient, '/dashboard')));
    final drafts = ref.watch(apiGet(pp(patient, '/ai-drafts')));
    return RefreshIndicator(
      onRefresh: () async => ref.invalidate(apiGet(pp(patient, '/dashboard'))),
      child: CgPage(
        title:
            'Welcome back, ${(me?['display_name'] ?? '').toString().split(' ').first}',
        subtitle: dayLong(DateTime.now()),
        showHeader: false,
        actions: [
          if (canWrite(patient))
            OutlinedButton.icon(
              onPressed: () => showMealSheet(context, ref, patient),
              icon: const Icon(Icons.restaurant_rounded),
              label: const Text('Log meal'),
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(apiGet(pp(patient, '/dashboard'))),
            icon: const Icon(Icons.refresh),
          ),
        ],
        child: dash.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            e,
            onRetry: () => ref.invalidate(apiGet(pp(patient, '/dashboard'))),
          ),
          data: (d) {
            final data = d as Json;
            final adherence = data['medication_reported_taken_7d'] as Json;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  child: Row(
                    children: [
                      PersonAvatar(
                        name: patient['display_name'] as String,
                        photoUrl:
                            (patient['photo'] as Map?)?['thumb_url'] as String?,
                        size: 56,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              patient['display_name'] as String,
                              style: context.text.titleLarge,
                            ),
                            Text(
                              [
                                if (patient['age'] != null)
                                  'Age ${patient['age']}',
                                if (patient['preferred_name'] != null)
                                  'Called "${patient['preferred_name']}"',
                                patient['reply_language'] == 'mirror'
                                    ? 'AUNiM replies in their language'
                                    : 'AUNiM replies in ${langLabel(patient['reply_language'] as String)}',
                              ].join(' · '),
                              style: context.text.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${(data['devices'] as Json)['online']} of ${(data['devices'] as Json)['total']} devices online',
                              style: context.text.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => context.go('/c/patient'),
                        child: const Text('View Profile'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                CardGrid(
                  max: 4,
                  minWidth: 170,
                  children: [
                    StatTile(
                      value: '${data['today_reminders']}',
                      label: "Today's reminders",
                      icon: Icons.alarm_rounded,
                      onTap: () => context.go('/c/schedule'),
                    ),
                    StatTile(
                      value: '${data['pending']}',
                      label: 'Still to come / active',
                      icon: Icons.pending_actions_rounded,
                      color: AppColors.blue,
                      onTap: () => context.go('/c/schedule'),
                    ),
                    StatTile(
                      value: '${data['unusual_events']}',
                      label: 'Missed · no info · SOS today',
                      icon: Icons.report_gmailerrorred_rounded,
                      color: AppColors.red,
                      onTap: () => context.go('/c/alerts'),
                    ),
                    StatTile(
                      value: adherence['percent'] == null
                          ? '—'
                          : '${adherence['percent']}%',
                      label: 'Medicine reported taken (7 days)',
                      icon: Icons.medication_rounded,
                      color: AppColors.green,
                      onTap: () => context.go('/c/reports'),
                    ),
                  ],
                ),
                drafts.maybeWhen(
                  data: (list) => (list as List).isEmpty
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: AppCard(
                            color: AppColors.purpleSoft,
                            onTap: () => context.go('/c/memories'),
                            child: Row(
                              children: [
                                const IconBadge(
                                  Icons.auto_awesome_rounded,
                                  color: AppColors.purple,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    '${list.length} AI draft${list.length == 1 ? '' : 's'} need your review',
                                    style: context.text.titleSmall,
                                  ),
                                ),
                                const Text('Review'),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                  orElse: () => const SizedBox.shrink(),
                ),
                const SizedBox(height: 14),
                CardGrid(
                  max: 2,
                  minWidth: 360,
                  children: [
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionTitle(
                            'Recent activity',
                            trailing: TextButton(
                              onPressed: () => context.go('/c/activity'),
                              child: const Text('Timeline'),
                            ),
                          ),
                          if ((data['recent_activity'] as List).isEmpty)
                            Text(
                              'Nothing recorded yet today.',
                              style: context.text.bodySmall,
                            ),
                          for (final i
                              in (data['recent_activity'] as List).cast<Json>())
                            TimelineRow(item: i, compact: true),
                        ],
                      ),
                    ),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionTitle(
                            'Upcoming',
                            subtitle: 'Today',
                            trailing: TextButton(
                              onPressed: () => context.go('/c/schedule'),
                              child: const Text('Schedule'),
                            ),
                          ),
                          if ((data['upcoming'] as List).isEmpty)
                            Text(
                              'Nothing else today.',
                              style: context.text.bodySmall,
                            ),
                          for (final o
                              in (data['upcoming'] as List).cast<Json>())
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 74,
                                    child: Text(
                                      occTime(o),
                                      style: context.text.labelMedium,
                                    ),
                                  ),
                                  IconBadge(
                                    kindIcon(o),
                                    color: kindColor(o['kind'] as String),
                                    size: 32,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      (o['title'] ?? o['kind']) as String,
                                      style: context.text.bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
