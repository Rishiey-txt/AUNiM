import '../../core/conversation_languages.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';

String langLabel(String code) =>
    conversationLanguages[code] ??
    (code == 'mirror' ? 'their own language' : code);

IconData kindIcon(Json o) {
  final icon = (o['icon'] ?? o['kind']) as String;
  return switch (icon) {
    'medication' => Icons.medication_rounded,
    'birthday' => Icons.cake_rounded,
    'anniversary' => Icons.favorite_rounded,
    'visit' => Icons.waving_hand_rounded,
    'appointment' => Icons.local_hospital_rounded,
    'wake' => Icons.wb_sunny_rounded,
    'hygiene' => Icons.shower_rounded,
    'meal' || 'breakfast' || 'lunch' || 'dinner' => Icons.restaurant_rounded,
    'walk' || 'exercise' => Icons.directions_walk_rounded,
    'rest' || 'bedtime' => Icons.bedtime_rounded,
    'family' => Icons.diversity_3_rounded,
    'prayer' => Icons.self_improvement_rounded,
    'water' => Icons.water_drop_rounded,
    'tea' => Icons.emoji_food_beverage_rounded,
    'music' => Icons.music_note_rounded,
    'event' || 'general' => Icons.event_rounded,
    _ => Icons.checklist_rounded,
  };
}

Color kindColor(String kind) => switch (kind) {
  'medication' => AppColors.red,
  'event' => AppColors.purple,
  _ => AppColors.blue,
};

/// Honest status labels: acknowledgement is never shown as "taken" (INV-03); missed vs unknown are distinct.
(String, Color) statusStyle(String status) => switch (status) {
  'reported_taken' => ('Reported taken', AppColors.green),
  'completed' => ('Done', AppColors.green),
  'acknowledged' => ('Acknowledged', AppColors.blue),
  'reported_not_taken' => ('Reported not taken', AppColors.amber),
  'snoozed' => ('Snoozed', AppColors.amber),
  'triggered' => ('Ringing · no answer yet', AppColors.orange),
  'missed' => ('No response', AppColors.red),
  'unknown' => ('No info from device', AppColors.red),
  'cancelled' => ('Cancelled', Colors.grey),
  'positive' => ('Positive', AppColors.green),
  'concern' => ('Concern', AppColors.red),
  'note' => ('Note', AppColors.blue),
  'sent' => ('Sent', AppColors.amber),
  'delivered' => ('Delivered', AppColors.blue),
  'queued' => ('Queued', AppColors.amber),
  'failed' => ('Failed', AppColors.red),
  'resolved' => ('Resolved', AppColors.green),
  _ => ('Scheduled', Colors.grey),
};

Widget statusChip(String status) {
  final (label, color) = statusStyle(status);
  return StatusChip(label, color: color);
}

String occTime(Json o) {
  final local = o['scheduled_for_local'] as String?;
  if (local != null) return DateFormat('h:mm a').format(DateTime.parse(local));
  return hm(parseUtc(o['scheduled_for_utc'] as String).toLocal());
}

String patientLocalTime(String iso, Json patient) {
  // Show instants in the device's zone with a hint; the patient's own zone is shown on the profile.
  return dateTimeShort(parseUtc(iso).toLocal());
}

class TimelineRow extends StatelessWidget {
  const TimelineRow({super.key, required this.item, this.compact = false});
  final Json item;
  final bool compact;

  IconData get _icon => switch (item['type'] as String) {
    'medication_reminder' => Icons.medication_rounded,
    'routine_reminder' => Icons.checklist_rounded,
    'event_reminder' => Icons.event_rounded,
    'memory_viewed' || 'memory_played' => Icons.photo_library_rounded,
    'conversation' => Icons.record_voice_over_rounded,
    'meal' => Icons.restaurant_rounded,
    'sos' => Icons.sos_rounded,
    'observation' => Icons.visibility_rounded,
    'caregiver_request' => Icons.front_hand_rounded,
    _ => Icons.circle_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final at = parseUtc(item['at'] as String).toLocal();
    final status = item['status'] as String?;
    final low = item['clock_confidence'] == 'low';
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 5 : 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(hm(at), style: context.text.labelMedium),
          ),
          IconBadge(
            _icon,
            size: 30,
            color: item['type'] == 'sos' ? AppColors.red : AppColors.orange,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title'] as String,
                  style: context.text.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!compact && item['detail'] != null)
                  Text(item['detail'] as String, style: context.text.bodySmall),
                if (!compact)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Source: ${item['source']}',
                        style: context.text.labelSmall,
                      ),
                      if (item['late'] == true)
                        const StatusChip(
                          'arrived late',
                          color: AppColors.amber,
                        ),
                      if (low)
                        const StatusChip(
                          'device clock uncertain',
                          color: AppColors.amber,
                        ),
                      for (final e
                          in (item['events'] as List? ?? []).cast<Json>())
                        Text(
                          '· ${e['label']} ${hm(parseUtc(e['at'] as String).toLocal())}',
                          style: context.text.labelSmall,
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (status != null) statusChip(status),
        ],
      ),
    );
  }
}

Future<void> showMealSheet(
  BuildContext context,
  WidgetRef ref,
  Json patient,
) async {
  var meal = 'breakfast';
  final desc = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(c).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Log a meal or drink', style: c.text.titleLarge),
            const SizedBox(height: 4),
            Text(
              'AUNiM only answers "what did I eat?" from entries like this.',
              style: c.text.bodySmall,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              children: [
                for (final m in [
                  'breakfast',
                  'lunch',
                  'dinner',
                  'snack',
                  'drink',
                ])
                  ChoiceChip(
                    label: Text(m[0].toUpperCase() + m.substring(1)),
                    selected: meal == m,
                    onSelected: (_) => set(() => meal = m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: desc,
              decoration: const InputDecoration(
                labelText: 'What was it? (optional)',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                final ok = await guard(
                  c,
                  () => Api.instance.post(pp(patient, '/meal-entries'), {
                    'meal': meal,
                    'description': desc.text.trim().isEmpty
                        ? null
                        : desc.text.trim(),
                  }),
                  success: 'Meal recorded',
                );
                if (ok != null && c.mounted) {
                  ref.invalidate(apiGet(pp(patient, '/dashboard')));
                  Navigator.pop(c);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    ),
  );
}

class VerificationBadge extends StatelessWidget {
  const VerificationBadge({super.key, required this.verification, this.source});
  final String verification;
  final String? source;

  @override
  Widget build(BuildContext context) {
    if (verification == 'verified') {
      return const StatusChip(
        'Verified',
        color: AppColors.green,
        icon: Icons.verified_rounded,
      );
    }
    if (source == 'ai_draft')
      return const StatusChip(
        'AI draft — needs review',
        color: AppColors.purple,
        icon: Icons.auto_awesome,
      );
    return const StatusChip('Unverified', color: AppColors.amber);
  }
}

// ------------------------------------------------------------------------------------------------------- wizard

class WizardStep {
  WizardStep({required this.title, required this.build, this.validate});
  final String title;
  final Widget Function(BuildContext context, void Function(VoidCallback) set)
  build;
  final String? Function()? validate;
}

/// Caregiver data-entry wizard (D6): steps -> review -> confirm -> done.
class Wizard extends StatefulWidget {
  const Wizard({
    super.key,
    required this.title,
    required this.steps,
    required this.review,
    required this.onSubmit,
  });
  final String title;
  final List<WizardStep> steps;
  final Widget Function(BuildContext context) review;
  final Future<bool> Function() onSubmit;

  @override
  State<Wizard> createState() => _WizardState();
}

class _WizardState extends State<Wizard> {
  int _i = 0;
  bool _busy = false;
  String? _error;

  int get _total => widget.steps.length + 1;
  bool get _onReview => _i == widget.steps.length;

  Future<void> _next() async {
    if (!_onReview) {
      final err = widget.steps[_i].validate?.call();
      setState(() => _error = err);
      if (err == null) setState(() => _i++);
      return;
    }
    setState(() => _busy = true);
    final ok = await widget.onSubmit();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final titles = [...widget.steps.map((s) => s.title), 'Review'];
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(widget.title, style: context.text.titleLarge),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context, false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var k = 0; k < _total; k++)
                    Expanded(
                      child: Container(
                        height: 5,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: k <= _i ? AppColors.orange : context.line,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Step ${_i + 1} of $_total · ${titles[_i]}',
                style: context.text.labelMedium,
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: StatefulBuilder(
                    builder: (c, set) => _onReview
                        ? widget.review(c)
                        : widget.steps[_i].build(c, (fn) => setState(fn)),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  if (_i > 0)
                    TextButton(
                      onPressed: () => setState(() => _i--),
                      child: const Text('Back'),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _busy ? null : _next,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(_onReview ? 'Confirm & save' : 'Next'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> openWizard(BuildContext context, Wizard w) async =>
    (await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => w,
    )) ??
    false;

class ReviewRow extends StatelessWidget {
  const ReviewRow(this.label, this.value, {super.key});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(
            label,
            style: context.text.labelMedium?.copyWith(color: context.inkSoft),
          ),
        ),
        Expanded(
          child: Text(
            value.isEmpty ? '—' : value,
            style: context.text.bodyMedium,
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------------------------------------------- pickers

class TimesEditor extends StatelessWidget {
  const TimesEditor({super.key, required this.times, required this.onChanged});
  final List<String> times;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final t in times)
          InputChip(
            label: Text(
              DateFormat('h:mm a').format(DateFormat('HH:mm').parse(t)),
            ),
            tooltip: 'Change time',
            onPressed: () async {
              final cur = DateFormat('HH:mm').parse(t);
              final picked = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: cur.hour, minute: cur.minute),
              );
              if (picked == null) return;
              final v =
                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
              onChanged(({...times..remove(t), v}.toList()..sort()));
            },
            onDeleted: times.length > 1
                ? () => onChanged([...times]..remove(t))
                : null,
          ),
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Add time'),
          onPressed: () async {
            final picked = await showTimePicker(
              context: context,
              initialTime: const TimeOfDay(hour: 8, minute: 0),
            );
            if (picked != null) {
              final v =
                  '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
              onChanged(({...times, v}.toList()..sort()));
            }
          },
        ),
      ],
    );
  }
}

/// RRULE builder for the common cases: daily, chosen weekdays, monthly, yearly, once.
class RepeatPicker extends StatelessWidget {
  const RepeatPicker({
    super.key,
    required this.rrule,
    required this.onChanged,
    this.allowOnce = false,
  });
  final String? rrule;
  final ValueChanged<String?> onChanged;
  final bool allowOnce;

  static const _days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  @override
  Widget build(BuildContext context) {
    final r = rrule ?? '';
    final mode = r.isEmpty
        ? 'once'
        : r.contains('WEEKLY')
        ? 'weekly'
        : r.contains('MONTHLY')
        ? 'monthly'
        : r.contains('YEARLY')
        ? 'yearly'
        : 'daily';
    final selected =
        RegExp(r'BYDAY=([A-Z,]+)')
            .firstMatch(r)
            ?.group(1)
            ?.split(',')
            .toSet() ??
        {'MO'};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (allowOnce)
              ChoiceChip(
                label: const Text('Once'),
                selected: mode == 'once',
                onSelected: (_) => onChanged(null),
              ),
            ChoiceChip(
              label: const Text('Every day'),
              selected: mode == 'daily',
              onSelected: (_) => onChanged('FREQ=DAILY'),
            ),
            ChoiceChip(
              label: const Text('Some days'),
              selected: mode == 'weekly',
              onSelected: (_) =>
                  onChanged('FREQ=WEEKLY;BYDAY=${selected.join(',')}'),
            ),
            ChoiceChip(
              label: const Text('Monthly'),
              selected: mode == 'monthly',
              onSelected: (_) => onChanged('FREQ=MONTHLY'),
            ),
            ChoiceChip(
              label: const Text('Yearly'),
              selected: mode == 'yearly',
              onSelected: (_) => onChanged('FREQ=YEARLY'),
            ),
          ],
        ),
        if (mode == 'weekly') ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            children: [
              for (final d in _days)
                FilterChip(
                  label: Text(d[0] + d[1].toLowerCase()),
                  selected: selected.contains(d),
                  onSelected: (v) {
                    final s = {...selected};
                    v ? s.add(d) : s.remove(d);
                    if (s.isEmpty) return;
                    onChanged(
                      'FREQ=WEEKLY;BYDAY=${_days.where(s.contains).join(',')}',
                    );
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}

String describeRrule(String? r) {
  if (r == null || r.isEmpty) return 'Once';
  if (r.contains('WEEKLY')) {
    final days = RegExp(r'BYDAY=([A-Z,]+)').firstMatch(r)?.group(1) ?? '';
    return 'Weekly on ${days.replaceAll(',', ', ')}';
  }
  if (r.contains('MONTHLY')) return 'Monthly';
  if (r.contains('YEARLY')) return 'Yearly';
  return 'Every day';
}

class LeadTimesPicker extends StatelessWidget {
  const LeadTimesPicker({
    super.key,
    required this.leads,
    required this.onChanged,
  });
  final List<int> leads;
  final ValueChanged<List<int>> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (m, label) in [
        (0, 'At the time'),
        (10, '10 min before'),
        (30, '30 min before'),
        (60, '1 hour before'),
        (1440, '1 day before'),
      ])
        FilterChip(
          label: Text(label),
          selected: leads.contains(m),
          onSelected: (v) {
            final s = {...leads};
            v ? s.add(m) : s.remove(m);
            if (s.isEmpty) s.add(0);
            onChanged(s.toList()..sort());
          },
        ),
    ],
  );
}
