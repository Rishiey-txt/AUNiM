import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// Medication management (reference 14). Name, dosage and instructions are caregiver-entered and shown verbatim
/// everywhere; the companion can never change them (INV-02).
class MedicationPage extends ConsumerWidget {
  const MedicationPage({super.key, required this.patient});
  final Json patient;

  String get _path => pp(patient, '/medications');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final write = canWrite(patient);
    return CgPage(
      title: 'Medication schedule',
      subtitle: 'AUNiM reminds and records answers. It never changes doses or gives medical advice.',
      scroll: false,
      showHeader: false,
      child: Column(
        children: [
          Expanded(
            child: ref
                .watch(apiGet(_path))
                .when(
                  loading: () => const LoadingView(),
                  error: (e, _) => ErrorView(
                    e,
                    onRetry: () => ref.invalidate(apiGet(_path)),
                  ),
                  data: (d) {
                    final list = (d as List).cast<Json>();
                    if (list.isEmpty) {
                      return EmptyView(
                        icon: Icons.medication_outlined,
                        title: 'No medications yet',
                        body: 'Add each medicine with its times. Reminders ring on the patient\'s device.',
                      );
                    }
                    return ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        for (final m in list)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _MedCard(
                              med: m,
                              patient: patient,
                              write: write,
                            ),
                          ),
                      ],
                    );
                  },
                ),
          ),
          if (write)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => medicationWizard(context, ref, patient),
                  icon: const Icon(Icons.add),
                  label: const Text('Add medication'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MedCard extends ConsumerWidget {
  const _MedCard({
    required this.med,
    required this.patient,
    required this.write,
  });
  final Json med;
  final Json patient;
  final bool write;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paused = med['paused'] == true;
    Future<void> act(String a) async {
      if (a == 'discontinue' &&
          !await confirm(
            context,
            'Discontinue ${med['name']}?',
            'All future reminders are cancelled. History is kept.',
            danger: true,
          )) {
        return;
      }
      if (!context.mounted) return;
      await guard(
        context,
        () => Api.instance.post(pp(patient, '/medications/${med['id']}/$a')),
      );
      ref.invalidate(apiGet(pp(patient, '/medications')));
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBadge(
                Icons.medication_rounded,
                color: AppColors.red,
                size: 46,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            med['name'] as String,
                            style: context.text.titleMedium,
                          ),
                        ),
                        if (paused) ...[
                          const SizedBox(width: 8),
                          const StatusChip('Paused', color: AppColors.amber),
                        ],
                      ],
                    ),
                    Text(
                      med['dosage_text'] as String,
                      style: context.text.bodyMedium,
                    ),
                    if (med['instructions_text'] != null)
                      Text(
                        med['instructions_text'] as String,
                        style: context.text.bodySmall,
                      ),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final t in (med['times'] as List).cast<String>())
                    StatusChip(
                      DateFormat('h:mm a').format(DateFormat('HH:mm').parse(t)),
                      color: AppColors.orange,
                    ),
                ],
              ),
              if (write)
                PopupMenuButton<String>(
                  onSelected: (v) => v == 'edit'
                      ? medicationWizard(context, ref, patient, existing: med)
                      : act(v),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(
                      value: paused ? 'resume' : 'pause',
                      child: Text(
                        paused ? 'Resume reminders' : 'Pause reminders',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'discontinue',
                      child: Text('Discontinue'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${describeRrule(med['rrule'] as String?)}${med['end_date'] != null ? ' until ${med['end_date']}' : ''}',
            style: context.text.labelSmall,
          ),
          if ((med['today'] as List).isNotEmpty) ...[
            const Divider(height: 22),
            Text('Today', style: context.text.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final o in (med['today'] as List).cast<Json>())
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(occTime(o), style: context.text.labelMedium),
                      const SizedBox(width: 6),
                      statusChip(o['status'] as String),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

Future<void> medicationWizard(
  BuildContext context,
  WidgetRef ref,
  Json patient, {
  Json? existing,
}) async {
  final name = TextEditingController(text: existing?['name'] as String? ?? '');
  final dosage = TextEditingController(
    text: existing?['dosage_text'] as String? ?? '',
  );
  final instr = TextEditingController(
    text: existing?['instructions_text'] as String? ?? '',
  );
  var times = ((existing?['times'] as List?) ?? ['08:00']).cast<String>();
  String? rrule = existing == null
      ? 'FREQ=DAILY'
      : (existing['rrule'] as String? ?? 'FREQ=DAILY');
  String? endDate = existing?['end_date'] as String?;
  final rem = (existing?['reminders'] as Map?) ?? {};
  var leads = ((rem['lead_times_min'] as List?) ?? [0]).cast<int>();
  var followup = (rem['followup_window_min'] as int?) ?? 30;
  var maxSnoozes = (rem['max_snoozes'] as int?) ?? 2;
  var escalate = (rem['escalate_on_unconfirmed'] as bool?) ?? true;
  final ok = await openWizard(
    context,
    Wizard(
      title: existing == null ? 'Add medication' : 'Edit medication',
      steps: [
        WizardStep(
          title: 'What',
          validate: () => name.text.trim().isEmpty || dosage.text.trim().isEmpty
              ? 'Name and dosage are required'
              : null,
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Medicine name, e.g. "BP Tablet" or "Metformin"',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dosage,
                decoration: const InputDecoration(
                  labelText:
                      'Dosage, exactly as prescribed — e.g. "500 mg, 1 tablet"',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: instr,
                decoration: const InputDecoration(
                  labelText: 'Instructions (optional) — e.g. "After breakfast"',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              Text(
                'These words are shown and read out exactly as you type them.',
                style: c.text.bodySmall,
              ),
            ],
          ),
        ),
        WizardStep(
          title: 'When',
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Times', style: c.text.labelMedium),
              const SizedBox(height: 6),
              TimesEditor(times: times, onChanged: (v) => set(() => times = v)),
              const SizedBox(height: 16),
              Text('Repeat', style: c.text.labelMedium),
              const SizedBox(height: 6),
              RepeatPicker(
                rrule: rrule,
                onChanged: (v) => set(() => rrule = v ?? 'FREQ=DAILY'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('Until', style: c.text.labelMedium),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: c,
                        initialDate: DateTime.now().add(
                          const Duration(days: 30),
                        ),
                        firstDate: DateTime.now(),
                        lastDate: DateTime(2100),
                      );
                      set(
                        () => endDate = d == null
                            ? null
                            : DateFormat('yyyy-MM-dd').format(d),
                      );
                    },
                    child: Text(endDate ?? 'No end date'),
                  ),
                  if (endDate != null)
                    IconButton(
                      onPressed: () => set(() => endDate = null),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ],
          ),
        ),
        WizardStep(
          title: 'Reminders',
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Remind', style: c.text.labelMedium),
              const SizedBox(height: 6),
              LeadTimesPicker(
                leads: leads,
                onChanged: (v) => set(() => leads = v),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(child: Text('"Later" allowed up to')),
                  DropdownButton<int>(
                    value: maxSnoozes,
                    items: [
                      for (final n in [0, 1, 2, 3, 4])
                        DropdownMenuItem(value: n, child: Text('$n times')),
                    ],
                    onChanged: (v) => set(() => maxSnoozes = v ?? 2),
                  ),
                ],
              ),
              Row(
                children: [
                  const Expanded(child: Text('Treat as unanswered after')),
                  DropdownButton<int>(
                    value: followup,
                    items: [
                      for (final n in [15, 30, 45, 60, 120])
                        DropdownMenuItem(value: n, child: Text('$n min')),
                    ],
                    onChanged: (v) => set(() => followup = v ?? 30),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: escalate,
                onChanged: (v) => set(() => escalate = v),
                title: const Text(
                  'Alert caregivers when unanswered or reported not taken',
                ),
              ),
            ],
          ),
        ),
      ],
      review: (c) => Column(
        children: [
          ReviewRow('Medicine', name.text.trim()),
          ReviewRow('Dosage', dosage.text.trim()),
          ReviewRow('Instructions', instr.text.trim()),
          ReviewRow(
            'Times',
            times
                .map(
                  (t) =>
                      DateFormat('h:mm a').format(DateFormat('HH:mm').parse(t)),
                )
                .join(', '),
          ),
          ReviewRow(
            'Repeat',
            '${describeRrule(rrule)}${endDate != null ? ' until $endDate' : ''}',
          ),
          ReviewRow(
            'Reminders',
            leads
                .map((m) => m == 0 ? 'at the time' : '$m min before')
                .join(', '),
          ),
          ReviewRow(
            'Escalation',
            escalate ? 'After $followup min without an answer' : 'Off',
          ),
        ],
      ),
      onSubmit: () async {
        final body = {
          'name': name.text.trim(),
          'dosage_text': dosage.text.trim(),
          'instructions_text': instr.text.trim().isEmpty
              ? null
              : instr.text.trim(),
          'repeat': {
            'times': times,
            'rrule': rrule,
            'end_date': endDate,
            if (existing?['start_date'] != null)
              'start_date': existing!['start_date'],
          },
          'reminders': {
            'lead_times_min': leads,
            'followup_window_min': followup,
            'max_snoozes': maxSnoozes,
            'escalate_on_unconfirmed': escalate,
          },
        };
        final r = await guard(
          context,
          () => existing == null
              ? Api.instance.post(pp(patient, '/medications'), body)
              : Api.instance.patch(
                  pp(patient, '/medications/${existing['id']}'),
                  body,
                ),
        );
        return r != null;
      },
    ),
  );
  if (ok) ref.invalidate(apiGet(pp(patient, '/medications')));
}
