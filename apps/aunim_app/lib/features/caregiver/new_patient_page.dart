import '../../core/profile_validation.dart';
import '../../core/conversation_languages.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/widgets/common.dart';
import 'patient_page.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// Create a patient (the creator becomes admin, T1.4) or join one with an invite code.
class NewPatientPage extends ConsumerStatefulWidget {
  const NewPatientPage({super.key});

  @override
  ConsumerState<NewPatientPage> createState() => _NewPatientPageState();
}

class _NewPatientPageState extends ConsumerState<NewPatientPage> {
  final _name = TextEditingController();
  final _preferred = TextEditingController();
  final _year = TextEditingController();
  final _relationship = TextEditingController();
  final _invite = TextEditingController();
  String _lang = 'mirror';
  String _tz = 'Asia/Kolkata';
  bool _busy = false;

  Future<void> _create() async {
    if (_name.text.trim().isEmpty)
      return toast(context, 'Enter their name', error: true);
    final year = _year.text.trim();
    final yearError = validateOptionalBirthYear(year);
    if (yearError != null) return toast(context, yearError, error: true);
    setState(() => _busy = true);
    final p = await guard(
      context,
      () => Api.instance.post('/v1/patients', {
        'display_name': _name.text.trim(),
        'preferred_name': _preferred.text.trim().isEmpty
            ? null
            : _preferred.text.trim(),
        'birth_year': int.tryParse(year),
        'reply_language': _lang,
        'timezone': _tz,
        'relationship': _relationship.text.trim().isEmpty
            ? null
            : _relationship.text.trim(),
      }),
    ) as Json?;
    setState(() => _busy = false);
    if (p == null) return;
    await ref.read(sessionProvider.notifier).selectPatient(p['id'] as String);
    ref.invalidate(patientsProvider);
    if (mounted) context.go('/c/dashboard');
  }

  Future<void> _join() async {
    if (_invite.text.trim().isEmpty) return;
    final p = await guard(
      context,
      () => Api.instance.post('/v1/invites/accept', {
        'code': _invite.text.trim(),
      }),
    ) as Json?;
    if (p == null) return;
    await ref.read(sessionProvider.notifier).selectPatient(p['id'] as String);
    ref.invalidate(patientsProvider);
    if (mounted) context.go('/c/dashboard');
  }

  @override
  Widget build(BuildContext context) {
    return CgPage(
      title: 'Who are you caring for?',
      subtitle: 'Set up their profile, then pair their phone or tablet',
      child: CardGrid(
        max: 2,
        minWidth: 360,
        children: [
          AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Add a person'),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Full name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _preferred,
                  decoration: const InputDecoration(
                    labelText: 'What AUNiM should call them (e.g. Amma, Paati)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _year,
                  decoration: const InputDecoration(
                    labelText: 'Year of birth (optional)',
                  ),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _relationship,
                  decoration: const InputDecoration(
                    labelText: 'You are their… (e.g. son)',
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Language',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final l in ['mirror', ...conversationLanguages.keys])
                      ChoiceChip(
                        label: Text(
                          l == 'mirror' ? 'Same as they speak' : langLabel(l),
                        ),
                        selected: _lang == l,
                        onSelected: (_) => setState(() => _lang = l),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _tz,
                  decoration: const InputDecoration(
                    labelText: 'Their time zone',
                  ),
                  items: [
                    for (final t in timezones)
                      DropdownMenuItem(value: t, child: Text(t)),
                  ],
                  onChanged: (v) => setState(() => _tz = v ?? _tz),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _create,
                  child: const Text('Create profile'),
                ),
              ],
            ),
          ),
          AppCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle(
                  'Join a care team',
                  subtitle: 'Another caregiver sent you an invite code',
                ),
                TextField(
                  controller: _invite,
                  decoration: const InputDecoration(labelText: 'Invite code'),
                ),
                const SizedBox(height: 14),
                OutlinedButton(onPressed: _join, child: const Text('Join')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
