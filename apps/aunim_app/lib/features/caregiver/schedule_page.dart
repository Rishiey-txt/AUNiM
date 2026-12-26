import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

const routineIcons = {
  'wake': 'Wake up',
  'hygiene': 'Hygiene',
  'breakfast': 'Breakfast',
  'lunch': 'Lunch',
  'dinner': 'Dinner',
  'walk': 'Walk',
  'rest': 'Rest',
  'family': 'Family time',
  'prayer': 'Prayer',
  'water': 'Water',
  'tea': 'Tea',
  'exercise': 'Exercise',
  'music': 'Music',
  'bedtime': 'Bedtime',
  'routine': 'Other',
};

class SchedulePage extends ConsumerStatefulWidget {
  const SchedulePage({super.key, required this.patient});
  final Json patient;

  @override
  ConsumerState<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends ConsumerState<SchedulePage>
    with SingleTickerProviderStateMixin {
  DateTime _day = DateTime.now();
  late final TabController _tabs;
  Json get p => widget.patient;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this)
      ..addListener(() {
        if (!_tabs.indexIsChanging && mounted) setState(() {});
      });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final write = canWrite(p);
    return CgPage(
      title: 'Schedule',
      subtitle: 'Reminders are copied to the patient\'s device and ring from there, even offline',
      scroll: false,
      showHeader: false,
      actions: const [],
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(text: 'Daily routine'),
                Tab(text: 'Appointments & events'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
                _tabWithAction(
                  _routines(write),
                  write,
                  'Add daily routine',
                  _routineWizard,
                ),
                _tabWithAction(
                  _events(write),
                  write,
                  'Add appointment or event',
                  _eventWizard,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabWithAction(
    Widget content,
    bool write,
    String label,
    VoidCallback onPressed,
  ) {
    return SingleChildScrollView(
      child: Column(
        children: [
          content,
          if (write)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Align(
                alignment: Alignment.center,
                child: FilledButton.icon(
                  onPressed: onPressed,
                  icon: const Icon(Icons.add),
                  label: Text(label),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _routines(bool write) {
    final path = pp(p, '/routines');
    return ref
        .watch(apiGet(path))
        .when(
          loading: () => const LoadingView(),
          error: (e, _) =>
              ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
          data: (d) {
            final list = (d as List).cast<Json>();
            if (list.isEmpty) {
              return EmptyView(
                icon: Icons.checklist_rounded,
                title: 'No routine yet',
                body: 'Add the steps of a usual day — waking, meals, a walk, bedtime.',
              );
            }
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  for (final r in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        onTap: write ? () => _routineWizard(existing: r) : null,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 90,
                              child: Text(
                                (r['times'] as List)
                                    .map((t) => _t12(t as String))
                                    .join('\n'),
                                style: context.text.labelLarge,
                              ),
                            ),
                            IconBadge(kindIcon(r), color: AppColors.blue),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r['name'] as String,
                                    style: context.text.titleSmall,
                                  ),
                                  Text(
                                    [
                                      describeRrule(r['rrule'] as String?),
                                      if ((r['steps'] as List).isNotEmpty)
                                        '${(r['steps'] as List).length} steps',
                                    ].join(' · '),
                                    style: context.text.bodySmall,
                                  ),
                                  Wrap(
                                    spacing: 6,
                                    children: [
                                      for (final o
                                          in (r['today'] as List).cast<Json>())
                                        statusChip(o['status'] as String),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: r['active'] == true,
                              onChanged: write
                                  ? (v) async {
                                      await guard(
                                        context,
                                        () => Api.instance.patch(
                                          pp(p, '/routines/${r['id']}'),
                                          {'active': v},
                                        ),
                                      );
                                      ref.invalidate(apiGet(path));
                                    }
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
  }

  Widget _events(bool write) {
    final path = pp(p, '/calendar-events');
    return ref
        .watch(apiGet(path))
        .when(
          loading: () => const LoadingView(),
          error: (e, _) =>
              ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
          data: (d) {
            final list = (d as List).cast<Json>();
            if (list.isEmpty) {
              return EmptyView(
                icon: Icons.event_rounded,
                title: 'No appointments or events',
                body: 'Visits, doctor appointments, birthdays and anniversaries appear here.',
              );
            }
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  for (final e in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        onTap: write ? () => _eventWizard(existing: e) : null,
                        child: Row(
                          children: [
                            IconBadge(
                              kindIcon({'icon': e['kind']}),
                              color: AppColors.purple,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e['title'] as String,
                                    style: context.text.titleSmall,
                                  ),
                                  Text(
                                    [
                                      DateFormat('EEE d MMM yyyy, h:mm a')
                                          .format(
                                            DateTime.parse(
                                              e['starts_at_local'] as String,
                                            ),
                                          ),
                                      if (e['rrule'] != null)
                                        describeRrule(e['rrule'] as String?),
                                      if (e['location'] != null) e['location'],
                                    ].join(' · '),
                                    style: context.text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            StatusChip(
                              e['kind'] as String,
                              color: AppColors.purple,
                            ),
                            if (write)
                              IconButton(
                                tooltip: 'Cancel event',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  if (!await confirm(
                                    context,
                                    'Cancel this event?',
                                    'Future reminders for it will be removed from the device.',
                                    danger: true,
                                  ))
                                    return;
                                  if (!mounted) return;
                                  await guard(
                                    context,
                                    () => Api.instance.delete(
                                      pp(p, '/calendar-events/${e['id']}'),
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
              ),
            );
          },
        );
  }

  Widget _dayView() {
    final day = DateFormat('yyyy-MM-dd').format(_day);
    final path = pp(p, '/occurrences?day=$day');
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(
            children: [
              IconButton(
                onPressed: () => setState(
                  () => _day = _day.subtract(const Duration(days: 1)),
                ),
                icon: const Icon(Icons.chevron_left),
              ),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _day,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2100),
                  );
                  if (d != null) setState(() => _day = d);
                },
                child: Text(DateFormat('EEEE, d MMMM').format(_day)),
              ),
              IconButton(
                onPressed: () =>
                    setState(() => _day = _day.add(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        Expanded(
          child: ref
              .watch(apiGet(path))
              .when(
                loading: () => const LoadingView(),
                error: (e, _) =>
                    ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
                data: (d) {
                  final list = (d as List).cast<Json>();
                  if (list.isEmpty)
                    return const EmptyView(
                      icon: Icons.event_available,
                      title: 'Nothing scheduled this day',
                    );
                  return ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      for (final o in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 80,
                                  child: Text(
                                    occTime(o),
                                    style: context.text.labelLarge,
                                  ),
                                ),
                                IconBadge(
                                  kindIcon(o),
                                  color: kindColor(o['kind'] as String),
                                  size: 34,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (o['title'] ?? '') as String,
                                        style: context.text.titleSmall,
                                      ),
                                      if (o['dosage_text'] != null)
                                        Text(
                                          o['dosage_text'] as String,
                                          style: context.text.bodySmall,
                                        ),
                                      if (o['late'] == true)
                                        const Text(
                                          'Device evidence arrived late',
                                          style: TextStyle(
                                            color: AppColors.amber,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                statusChip(o['status'] as String),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
        ),
      ],
    );
  }

  String _t12(String hhmm) =>
      DateFormat('h:mm a').format(DateFormat('HH:mm').parse(hhmm));

  Future<void> _routineWizard({Json? existing}) async {
    final name = TextEditingController(
      text: existing?['name'] as String? ?? '',
    );
    final desc = TextEditingController(
      text: existing?['description'] as String? ?? '',
    );
    var icon = (existing?['icon'] as String?) ?? 'routine';
    var times = ((existing?['times'] as List?) ?? ['08:00']).cast<String>();
    String? rrule = existing == null
        ? 'FREQ=DAILY'
        : existing['rrule'] as String?;
    final steps = ((existing?['steps'] as List?) ?? [])
        .map((s) => (s as Map)['text'] as String)
        .toList();
    final stepCtrl = TextEditingController();
    var escalate =
        ((existing?['reminders'] as Map?)?['escalate_on_unconfirmed'] ?? false)
            as bool;
    final ok = await openWizard(
      context,
      Wizard(
        title: existing == null ? 'New routine item' : 'Edit routine item',
        steps: [
          WizardStep(
            title: 'What',
            validate: () => name.text.trim().isEmpty
                ? 'Give it a name, e.g. "Morning walk"'
                : null,
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Routine name',
                    helperText: 'This is the name AUNiM says to the patient',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: desc,
                  decoration: const InputDecoration(
                    labelText: 'Short note (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                Text('Icon', style: c.text.labelMedium),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in routineIcons.entries)
                      ChoiceChip(
                        avatar: Icon(kindIcon({'icon': e.key}), size: 18),
                        label: Text(e.value),
                        selected: icon == e.key,
                        showCheckmark: false,
                        onSelected: (_) => set(() => icon = e.key),
                      ),
                  ],
                ),
              ],
            ),
          ),
          WizardStep(
            title: 'When',
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Time(s)', style: c.text.labelMedium),
                const SizedBox(height: 6),
                TimesEditor(
                  times: times,
                  onChanged: (v) => set(() => times = v),
                ),
                const SizedBox(height: 16),
                Text('Repeat', style: c.text.labelMedium),
                const SizedBox(height: 6),
                RepeatPicker(
                  rrule: rrule,
                  onChanged: (v) => set(() => rrule = v ?? 'FREQ=DAILY'),
                ),
              ],
            ),
          ),
          WizardStep(
            title: 'Steps',
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Optional step-by-step prompts shown on the reminder.',
                  style: c.text.bodySmall,
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < steps.length; i++)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(radius: 12, child: Text('${i + 1}')),
                    title: Text(steps[i]),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => set(() => steps.removeAt(i)),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: stepCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Add a step',
                        ),
                        onSubmitted: (v) => set(() {
                          if (v.trim().isNotEmpty) steps.add(v.trim());
                          stepCtrl.clear();
                        }),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.add_circle,
                        color: AppColors.orange,
                      ),
                      onPressed: () => set(() {
                        if (stepCtrl.text.trim().isNotEmpty)
                          steps.add(stepCtrl.text.trim());
                        stepCtrl.clear();
                      }),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: escalate,
                  onChanged: (v) => set(() => escalate = v),
                  title: const Text('Alert caregivers if not confirmed'),
                ),
              ],
            ),
          ),
        ],
        review: (c) => Column(
          children: [
            ReviewRow('Name', name.text.trim()),
            ReviewRow('Times', times.map(_t12).join(', ')),
            ReviewRow('Repeat', describeRrule(rrule)),
            ReviewRow('Steps', steps.join(' → ')),
            ReviewRow(
              'Escalation',
              escalate ? 'Alert caregivers if not confirmed' : 'Off',
            ),
          ],
        ),
        onSubmit: () async {
          final body = {
            'name': name.text.trim(),
            'description': desc.text.trim().isEmpty ? null : desc.text.trim(),
            'icon': icon,
            'steps': steps,
            'repeat': {'times': times, 'rrule': rrule},
            'reminders': {
              'followup_window_min': 60,
              'escalate_on_unconfirmed': escalate,
            },
          };
          final r = await guard(
            context,
            () => existing == null
                ? Api.instance.post(pp(p, '/routines'), body)
                : Api.instance.patch(
                    pp(p, '/routines/${existing['id']}'),
                    body,
                  ),
          );
          return r != null;
        },
      ),
    );
    if (ok) ref.invalidate(apiGet(pp(p, '/routines')));
  }

  Future<void> _eventWizard({Json? existing}) async {
    final title = TextEditingController(
      text: existing?['title'] as String? ?? '',
    );
    final location = TextEditingController(
      text: existing?['location'] as String? ?? '',
    );
    final notes = TextEditingController(
      text: existing?['notes'] as String? ?? '',
    );
    var kind = (existing?['kind'] as String?) ?? 'visit';
    var start = existing == null
        ? DateTime.now()
              .add(const Duration(days: 1))
              .copyWith(hour: 17, minute: 0)
        : DateTime.parse(existing['starts_at_local'] as String);
    String? rrule = existing?['rrule'] as String?;
    String? familyId = existing?['family_member_id'] as String?;
    var leads =
        (((existing?['schedule'] as Map?)?['lead_times_min'] as List?) ??
                [60, 0])
            .cast<int>();
    final family = ((await ref.read(
      apiGet(pp(p, '/family-members')).future,
    )) as List).cast<Json>();
    if (!mounted) return;
    final ok = await openWizard(
      context,
      Wizard(
        title: existing == null ? 'New event' : 'Edit event',
        steps: [
          WizardStep(
            title: 'What',
            validate: () => title.text.trim().isEmpty
                ? 'Add a title, e.g. "Meena visiting"'
                : null,
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final k in [
                      'visit',
                      'appointment',
                      'birthday',
                      'anniversary',
                      'general',
                    ])
                      ChoiceChip(
                        avatar: Icon(kindIcon({'icon': k}), size: 18),
                        label: Text(k[0].toUpperCase() + k.substring(1)),
                        selected: kind == k,
                        showCheckmark: false,
                        onSelected: (_) => set(() {
                          kind = k;
                          if ((k == 'birthday' || k == 'anniversary') &&
                              rrule == null)
                            rrule = 'FREQ=YEARLY';
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: title,
                  decoration: const InputDecoration(
                    labelText: 'Title (spoken to the patient)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: familyId,
                  decoration: const InputDecoration(
                    labelText: 'Who is it about? (optional)',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Nobody in particular'),
                    ),
                    for (final f in family)
                      DropdownMenuItem(
                        value: f['id'] as String,
                        child: Text('${f['name']} (${f['relationship']})'),
                      ),
                  ],
                  onChanged: (v) => set(() => familyId = v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: location,
                  decoration: const InputDecoration(
                    labelText: 'Place (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notes,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          WizardStep(
            title: 'When',
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text(DateFormat('EEE d MMM yyyy').format(start)),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: c,
                          initialDate: start,
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2100),
                        );
                        if (d != null)
                          set(
                            () => start = start.copyWith(
                              year: d.year,
                              month: d.month,
                              day: d.day,
                            ),
                          );
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.schedule),
                      label: Text(DateFormat('h:mm a').format(start)),
                      onPressed: () async {
                        final t = await showTimePicker(
                          context: c,
                          initialTime: TimeOfDay.fromDateTime(start),
                        );
                        if (t != null)
                          set(
                            () => start = start.copyWith(
                              hour: t.hour,
                              minute: t.minute,
                            ),
                          );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Time is in the patient\'s time zone (${p['timezone']}).',
                  style: c.text.bodySmall,
                ),
                const SizedBox(height: 14),
                Text('Repeat', style: c.text.labelMedium),
                const SizedBox(height: 6),
                RepeatPicker(
                  rrule: rrule,
                  allowOnce: true,
                  onChanged: (v) => set(() => rrule = v),
                ),
              ],
            ),
          ),
          WizardStep(
            title: 'Reminders',
            build: (c, set) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Remind the patient', style: c.text.labelMedium),
                const SizedBox(height: 6),
                LeadTimesPicker(
                  leads: leads,
                  onChanged: (v) => set(() => leads = v),
                ),
              ],
            ),
          ),
        ],
        review: (c) => Column(
          children: [
            ReviewRow('Type', kind),
            ReviewRow('Title', title.text.trim()),
            ReviewRow(
              'When',
              '${DateFormat('EEE d MMM yyyy, h:mm a').format(start)} · ${describeRrule(rrule)}',
            ),
            ReviewRow(
              'Person',
              family
                  .where((f) => f['id'] == familyId)
                  .map((f) => f['name'] as String)
                  .join(),
            ),
            ReviewRow('Place', location.text.trim()),
            ReviewRow(
              'Reminders',
              leads
                  .map((m) => m == 0 ? 'at the time' : '$m min before')
                  .join(', '),
            ),
          ],
        ),
        onSubmit: () async {
          final body = {
            'title': title.text.trim(),
            'kind': kind,
            'starts_at_local': DateFormat("yyyy-MM-dd'T'HH:mm").format(start),
            'rrule': rrule,
            'location': location.text.trim().isEmpty
                ? null
                : location.text.trim(),
            'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
            'family_member_id': familyId,
            'reminders': {'lead_times_min': leads},
          };
          final r = await guard(
            context,
            () => existing == null
                ? Api.instance.post(pp(p, '/calendar-events'), body)
                : Api.instance.patch(
                    pp(p, '/calendar-events/${existing['id']}'),
                    body,
                  ),
          );
          return r != null;
        },
      ),
    );
    if (ok) ref.invalidate(apiGet(pp(p, '/calendar-events')));
  }
}
