import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// Behavioural observations (reference 16): written by caregivers, labelled for attention — never diagnoses (INV-05).
class ObservationsPage extends ConsumerWidget {
  const ObservationsPage({super.key, required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/observations');
    return CgPage(
      title: 'Observations',
      subtitle: 'Notes for the care team — not clinical assessments',
      showHeader: false,
      actions: [
        if (canWrite(patient))
          FilledButton.icon(
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add),
            label: const Text('Add observation'),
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
                return const EmptyView(
                  icon: Icons.visibility_outlined,
                  title: 'No observations yet',
                  body: 'Write down things worth sharing with the family or a doctor, e.g. "Enjoyed talking about childhood".',
                );
              }
              return Column(
                children: [
                  for (final o in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            IconBadge(
                              Icons.event_note_rounded,
                              color: statusStyle(o['label'] as String).$2,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    dateTimeShort(
                                      parseUtc(o['observed_at'] as String)
                                          .toLocal(),
                                    ),
                                    style: context.text.labelSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    o['summary_text'] as String,
                                    style: context.text.bodyLarge,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Source: ${o['source']} · ${o['disclaimer']}',
                                    style: context.text.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                            statusChip(o['label'] as String),
                            if (canWrite(patient))
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                                onPressed: () async {
                                  await guard(
                                    context,
                                    () => Api.instance.delete(
                                      pp(patient, '/observations/${o['id']}'),
                                    ),
                                  );
                                  ref.invalidate(apiGet(path));
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final text = TextEditingController();
    var label = 'note';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add observation'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: text,
                  maxLines: 4,
                  minLines: 2,
                  decoration: const InputDecoration(
                    labelText:
                        'What did you notice? Describe, don\'t diagnose.',
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (v, l, col) in [
                      ('positive', 'Positive', AppColors.green),
                      ('note', 'Note', AppColors.blue),
                      ('concern', 'Needs attention', AppColors.red),
                    ])
                      ChoiceChip(
                        label: Text(l),
                        selected: label == v,
                        selectedColor: col.withValues(alpha: 0.2),
                        onSelected: (_) => set(() => label = v),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || text.text.trim().isEmpty || !context.mounted) return;
    await guard(
      context,
      () => Api.instance.post(pp(patient, '/observations'), {
        'summary_text': text.text.trim(),
        'label': label,
      }),
      success: 'Observation saved',
    );
    ref.invalidate(apiGet(pp(patient, '/observations')));
  }
}
