import '../../core/profile_validation.dart';
import '../../core/conversation_languages.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

const timezones = [
  'Asia/Kolkata',
  'Asia/Colombo',
  'Asia/Singapore',
  'Asia/Kuala_Lumpur',
  'Asia/Dubai',
  'Europe/London',
  'America/New_York',
  'America/Toronto',
  'Australia/Sydney',
];

class PatientPage extends ConsumerStatefulWidget {
  const PatientPage({super.key, required this.patient});
  final Json patient;

  @override
  ConsumerState<PatientPage> createState() => _PatientPageState();
}

class _PatientPageState extends ConsumerState<PatientPage> {
  Json get p => widget.patient;

  static const _basicFields = [
    'display_name',
    'preferred_name',
    'date_of_birth',
    'about',
  ];
  static const _healthFields = ['health_notes'];
  static const _editableFields = [..._basicFields, ..._healthFields];

  late final _savedDetails = {
    for (final field in _editableFields) field: _detail(p, field),
  };
  late final _controllers = {
    for (final field in _editableFields)
      field: TextEditingController(text: _savedDetails[field]),
  };
  final _errors = <String, String>{};
  bool _savingDetails = false;

  static String _detail(Json patient, String field) =>
      patient[field] as String? ?? '';

  @override
  void didUpdateWidget(covariant PatientPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final field in _editableFields) {
      final value = _detail(p, field);
      if (value == _detail(oldWidget.patient, field)) continue;
      final controller = _controllers[field]!;
      if (controller.text.trim() == _savedDetails[field])
        controller.text = value;
      _savedDetails[field] = value;
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<bool> _save(Map<String, dynamic> body, {String msg = 'Saved'}) async {
    final patient = p;
    final r = await guard(
      context,
      () => Api.instance.patch(pp(patient, ''), body),
      success: msg,
    );
    if (r == null || !mounted) return false;
    ref.invalidate(patientsProvider);
    ref.invalidate(apiGet(pp(patient, '/dashboard')));
    return true;
  }

  Future<void> _saveDetails(List<String> fields) async {
    final changes = <String, dynamic>{};
    final errors = <String, String>{};
    for (final field in fields) {
      final value = _controllers[field]!.text.trim();
      if (value == _savedDetails[field]) continue;
      final error = switch (field) {
        'display_name' when value.isEmpty => 'Enter the patient’s full name',
        'date_of_birth' => validateOptionalBirthDate(value),
        _ => null,
      };
      if (error != null) errors[field] = error;
      changes[field] = field == 'date_of_birth' && value.isEmpty ? null : value;
    }
    if (errors.isNotEmpty) {
      setState(() => _errors.addAll(errors));
      return;
    }
    if (changes.isEmpty) return;

    final birthDate = changes['date_of_birth'] as String?;
    final body = {
      ...changes,
      if (birthDate != null) 'birth_year': int.parse(birthDate.substring(0, 4)),
    };
    setState(() => _savingDetails = true);
    final saved = await _save(body, msg: 'Patient details saved');
    if (!mounted) return;
    setState(() {
      _savingDetails = false;
      if (saved) {
        for (final entry in changes.entries) {
          _savedDetails[entry.key] = entry.value as String? ?? '';
        }
      }
    });
  }

  Widget _detailField(
    String field,
    String label,
    bool write, {
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: _controllers[field],
        enabled: write && !_savingDetails,
        minLines: 1,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          errorText: _errors[field],
        ),
        onChanged: (_) => setState(() => _errors.remove(field)),
      ),
    );
  }

  Widget _detailsTab(Widget content, List<String> fields, bool write) {
    final dirty = fields.any(
      (field) => _controllers[field]!.text.trim() != _savedDetails[field],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _scroll(content)),
        if (write)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: FilledButton(
              onPressed: dirty && !_savingDetails
                  ? () => _saveDetails(fields)
                  : null,
              child: Text(_savingDetails ? 'Saving…' : 'Save changes'),
            ),
          ),
      ],
    );
  }

  Future<void> _photo() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || !mounted) return;
    final f = files.first;
    final ext = (f.extension ?? 'jpg').toLowerCase();
    final mime = ext == 'png'
        ? 'image/png'
        : (ext == 'webp' ? 'image/webp' : 'image/jpeg');
    final media = await guard(
      context,
      () async => Api.instance.uploadMedia(
        p['id'] as String,
        'photo',
        mime,
        await f.readAsBytes(),
        filename: f.name,
      ),
    );
    if (media != null)
      await _save({'photo_media_id': media['id']}, msg: 'Photo updated');
  }

  @override
  Widget build(BuildContext context) {
    final write = canWrite(p);
    return DefaultTabController(
      length: 4,
      child: CgPage(
        title: 'Patient profile',
        subtitle: write
            ? 'Information AUNiM may use — only what you record here'
            : 'View only',
        showHeader: false,
        scroll: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  Tab(text: 'Basic info'),
                  Tab(text: 'Health info'),
                  Tab(text: 'Preferences'),
                  Tab(text: 'Caregivers'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _detailsTab(_basic(write), _basicFields, write),
                  _detailsTab(_health(write), _healthFields, write),
                  _scroll(_prefs(write)),
                  _scroll(_Caregivers(patient: p)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scroll(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: MaxWidth(max: 900, child: child),
  );

  Widget _basic(bool write) {
    final photo = (p['photo'] as Map?)?['url'] as String?;
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, c) {
          final fields = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _detailField('display_name', 'Full name', write),
              _detailField(
                'preferred_name',
                'Preferred name (how AUNiM addresses them)',
                write,
              ),
              _detailField(
                'date_of_birth',
                'Date of birth (YYYY-MM-DD)',
                write,
              ),
              _detailField(
                'about',
                'About (interests, life story highlights)',
                write,
                maxLines: 4,
              ),
            ],
          );
          final pic = Column(
            children: [
              SizedBox(
                width: 150,
                height: 150,
                child: ServerImage(photo, radius: 20),
              ),
              const SizedBox(height: 10),
              if (write)
                FilledButton.tonal(
                  onPressed: _photo,
                  child: Text(photo == null ? 'Add photo' : 'Change photo'),
                ),
            ],
          );
          return c.maxWidth > 620
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: fields),
                    const SizedBox(width: 24),
                    pic,
                  ],
                )
              : Column(children: [pic, const SizedBox(height: 16), fields]);
        },
      ),
    );
  }

  Widget _health(bool write) => AppCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Health notes for caregivers', style: context.text.titleMedium),
        const SizedBox(height: 4),
        Text(
          'Shown to caregivers exactly as written. AUNiM never interprets or speaks these notes, and gives no medical advice.',
          style: context.text.bodySmall,
        ),
        const SizedBox(height: 12),
        _detailField(
          'health_notes',
          'Notes (allergies, doctor contact, mobility…)',
          write,
          maxLines: 6,
        ),
      ],
    ),
  );

  Widget _prefs(bool write) {
    final sos = (p['sos_policy'] as Map).cast<String, dynamic>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Language & voice', style: context.text.titleMedium),
              const SizedBox(height: 12),
              Text('AUNiM replies in', style: context.text.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final l in ['mirror', ...conversationLanguages.keys])
                    ChoiceChip(
                      label: Text(
                        l == 'mirror' ? 'Same as they speak' : langLabel(l),
                      ),
                      selected: p['reply_language'] == l,
                      onSelected: write
                          ? (_) => _save({'reply_language': l})
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text('Speech speed', style: context.text.labelMedium),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final s in ['slow', 'normal'])
                    ChoiceChip(
                      label: Text(
                        s == 'slow' ? 'Slow (recommended)' : 'Normal',
                      ),
                      selected: p['speech_rate'] == s,
                      onSelected: write
                          ? (_) => _save({'speech_rate': s})
                          : null,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: timezones.contains(p['timezone'])
                    ? p['timezone'] as String
                    : null,
                decoration: const InputDecoration(labelText: 'Time zone'),
                hint: Text(p['timezone'] as String),
                items: [
                  for (final t in timezones)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: write ? (v) => _save({'timezone': v}) : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Emergency (SOS)', style: context.text.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Hold 1.5 s to send'),
                    selected: sos['confirm_mode'] == 'hold',
                    onSelected: write
                        ? (_) => _save({
                            'sos_policy': {'confirm_mode': 'hold'},
                          })
                        : null,
                  ),
                  ChoiceChip(
                    label: const Text('Tap, then confirm'),
                    selected: sos['confirm_mode'] == 'tap',
                    onSelected: write
                        ? (_) => _save({
                            'sos_policy': {'confirm_mode': 'tap'},
                          })
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Re-alert caregivers if nobody acknowledges within',
                    ),
                  ),
                  DropdownButton<int>(
                    value: (sos['escalate_after_min'] as num).toInt(),
                    items: [
                      for (final m in [1, 2, 3, 5, 10])
                        DropdownMenuItem(value: m, child: Text('$m min')),
                    ],
                    onChanged: write
                        ? (v) => _save({
                            'sos_policy': {'escalate_after_min': v},
                          })
                        : null,
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Include location in SOS alerts'),
                subtitle: const Text(
                  'Off by default. Only used if the device can provide it.',
                ),
                value: sos['location_enabled'] == true,
                onChanged: write
                    ? (v) => _save({
                        'sos_policy': {'location_enabled': v},
                      })
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              const IconBadge(Icons.pin_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settings PIN on the patient device',
                      style: context.text.titleSmall,
                    ),
                    Text(
                      p['has_settings_pin'] == true ? 'PIN is set' : 'No PIN yet — settings stay locked until you set one',
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
              if (write)
                OutlinedButton(
                  onPressed: _setPin,
                  child: Text(
                    p['has_settings_pin'] == true ? 'Change' : 'Set PIN',
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _setPin() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Caregiver PIN'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          obscureText: true,
          maxLength: 8,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: '4–8 digits'),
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
    );
    if (ok != true || ctrl.text.length < 4 || !mounted) return;
    final r = await guard(
      context,
      () => Api.instance.put(pp(p, '/settings-pin'), {'pin': ctrl.text}),
      success: 'PIN saved',
    );
    if (r == null) ref.invalidate(patientsProvider);
  }
}

class _Caregivers extends ConsumerWidget {
  const _Caregivers({required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/caregivers');
    final data = ref.watch(apiGet(path));
    final admin = isAdmin(patient);
    return data.when(
      loading: () => const LoadingView(),
      error: (e, _) =>
          ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
      data: (d) {
        final cgs = ((d as Json)['caregivers'] as List).cast<Json>();
        final invites = (d['pending_invites'] as List).cast<Json>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppCard(
              child: Column(
                children: [
                  SectionTitle(
                    'Care team',
                    subtitle: 'Every change is recorded in the audit log',
                    trailing: admin
                        ? FilledButton.icon(
                            onPressed: () => _invite(context, ref),
                            icon: const Icon(Icons.person_add_alt_1),
                            label: const Text('Invite'),
                          )
                        : null,
                  ),
                  for (final c in cgs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: PersonAvatar(name: c['display_name'] as String),
                      title: Text(
                        '${c['display_name']}${c['is_me'] == true ? ' (you)' : ''}',
                      ),
                      subtitle: Text(
                        [
                          c['email'],
                          c['relationship'],
                        ].whereType<String>().join(' · '),
                      ),
                      trailing: admin && c['is_me'] != true
                          ? PopupMenuButton<String>(
                              child: StatusChip(c['role'] as String),
                              onSelected: (v) async {
                                if (v == 'remove') {
                                  if (!await confirm(
                                    context,
                                    'Remove caregiver?',
                                    '${c['display_name']} will lose access.',
                                    danger: true,
                                  ))
                                    return;
                                  if (!context.mounted) return;
                                  await guard(
                                    context,
                                    () => Api.instance.delete(
                                      pp(
                                        patient,
                                        '/caregivers/${c['link_id']}',
                                      ),
                                    ),
                                  );
                                } else {
                                  await guard(
                                    context,
                                    () => Api.instance.patch(
                                      pp(
                                        patient,
                                        '/caregivers/${c['link_id']}',
                                      ),
                                      {'role': v},
                                    ),
                                  );
                                }
                                ref.invalidate(apiGet(path));
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'admin',
                                  child: Text('Make admin'),
                                ),
                                PopupMenuItem(
                                  value: 'editor',
                                  child: Text('Make editor'),
                                ),
                                PopupMenuItem(
                                  value: 'viewer',
                                  child: Text('Make viewer (read only)'),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove'),
                                ),
                              ],
                            )
                          : StatusChip(c['role'] as String),
                    ),
                ],
              ),
            ),
            if (invites.isNotEmpty) ...[
              const SizedBox(height: 14),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionTitle('Pending invites'),
                    for (final i in invites)
                      Text(
                        '${i['role']} · ${i['email'] ?? 'anyone with the code'} · expires ${i['expires_at'].toString().substring(0, 10)}',
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _invite(BuildContext context, WidgetRef ref) async {
    var role = 'editor';
    final email = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Invite a caregiver'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (final r in ['admin', 'editor', 'viewer'])
                    ChoiceChip(
                      label: Text(r),
                      selected: role == r,
                      onSelected: (_) => set(() => role = r),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: email,
                decoration: const InputDecoration(
                  labelText: 'Their email (for your reference)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Create invite code'),
            ),
          ],
        ),
      ),
    );
    if (go != true || !context.mounted) return;
    final inv = await guard(
      context,
      () => Api.instance.post(pp(patient, '/caregivers/invite'), {
        'role': role,
        if (email.text.trim().isNotEmpty) 'email': email.text.trim(),
      }),
    ) as Json?;
    ref.invalidate(apiGet(pp(patient, '/caregivers')));
    if (inv == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Share this invite code'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(inv['code'] as String, style: c.text.titleMedium),
            const SizedBox(height: 8),
            Text(
              'They sign in to AUNiM and choose "Join with an invite code". Valid for 7 days.',
              style: c.text.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: inv['code'] as String)),
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
