import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// Daily timeline with source labels; gaps are shown as "not recorded", never inferred (B5.7, T5.1).
class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key, required this.patient});
  final Json patient;

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  DateTime _day = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final path = pp(
      widget.patient,
      '/timeline?date=${DateFormat('yyyy-MM-dd').format(_day)}',
    );
    return CgPage(
      title: 'Daily Timeline',
      subtitle: 'What was recorded, and by whom',
      showHeader: false,
      actions: [
        if (canWrite(widget.patient))
          FilledButton.icon(
            onPressed: () async {
              await showMealSheet(context, ref, widget.patient);
              ref.invalidate(apiGet(path));
            },
            icon: const Icon(Icons.restaurant),
            label: const Text('Log meal'),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                onPressed: () => setState(
                  () => _day = _day.subtract(const Duration(days: 1)),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              OutlinedButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _day,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (d != null) setState(() => _day = d);
                },
                child: Text(DateFormat('EEE, d MMM').format(_day)),
              ),
              IconButton(
                onPressed:
                    _day.isBefore(
                      DateTime.now().subtract(const Duration(hours: 12)),
                    )
                    ? () => setState(
                        () => _day = _day.add(const Duration(days: 1)),
                      )
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ref
              .watch(apiGet(path))
              .when(
                loading: () => const LoadingView(),
                error: (e, _) =>
                    ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
                data: (d) {
                  final t = d as Json;
                  final items = (t['items'] as List).cast<Json>();
                  final gaps = (t['not_recorded'] as List).cast<Json>();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (gaps.isNotEmpty)
                        AppCard(
                          color: context.tint,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Not recorded:',
                                style: context.text.labelMedium,
                              ),
                              for (final g in gaps)
                                StatusChip(
                                  (g['meal'] as String),
                                  color: Colors.grey,
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 12),
                      AppCard(
                        child: items.isEmpty
                            ? const EmptyView(
                                icon: Icons.timeline,
                                title: 'Nothing recorded for this day',
                              )
                            : Column(
                                children: [
                                  for (final i in items) TimelineRow(item: i),
                                ],
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Times shown in this device\'s time zone. The patient\'s zone is ${t['timezone']}.',
                        style: context.text.labelSmall,
                      ),
                    ],
                  );
                },
              ),
        ],
      ),
    );
  }
}
