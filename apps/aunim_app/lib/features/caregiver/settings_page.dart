import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/profile_validation.dart';
import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../onboarding/landing_page.dart';
import 'providers.dart';
import 'shell.dart';

/// Caregiver settings (reference 19): account, AI services status, privacy/audit, server, sign out.
class CaregiverSettingsPage extends ConsumerWidget {
  const CaregiverSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me =
        ref.watch(sessionProvider.select((s) => s.caregiver)) ?? const {};
    final patient = ref.watch(currentPatientProvider).value;
    final memoryPath = patient == null
        ? null
        : pp(patient, '/conversation-memory');
    final memory = memoryPath == null ? null : ref.watch(apiGet(memoryPath));
    final status = ref.watch(apiGet('/v1/conversation/status'));
    final caregiverThemeMode = ref.watch(
      sessionProvider.select((s) => s.caregiverThemeMode),
    );
    final darkMode =
        caregiverThemeMode == ThemeMode.dark ||
        (caregiverThemeMode == ThemeMode.system &&
            Theme.of(context).brightness == Brightness.dark);
    final t = L10n.of(context);
    return CgPage(
      title: 'Settings',
      showHeader: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (memoryPath != null)
            memory!.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(e.toString()),
              data: (value) {
                final data = value as Json;
                Future<void> change(Future<dynamic> Function() action) async {
                  try {
                    await action();
                    ref.invalidate(apiGet(memoryPath));
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                }

                return AppCard(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Conversation memory'),
                        subtitle: const Text(
                          'Keep short summaries for 7 days. Turning off clears saved summaries.',
                        ),
                        value: data['enabled'] == true,
                        onChanged: canWrite(patient!)
                            ? (v) => change(
                                () => Api.instance.put(memoryPath, {
                                  'enabled': v,
                                }),
                              )
                            : null,
                      ),
                      for (final summary in data['summaries'] as List)
                        ListTile(
                          title: Text(summary['text'] as String),
                          subtitle: Text(
                            'AI draft · Expires ${summary['expires_at']}',
                          ),
                        ),
                      TextButton(
                        onPressed: canWrite(patient)
                            ? () =>
                                  change(() => Api.instance.delete(memoryPath))
                            : null,
                        child: const Text('Clear conversation summaries'),
                      ),
                    ],
                  ),
                );
              },
            ),
          AppCard(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(
                    darkMode
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                  ),
                  title: Text(t.theme),
                  subtitle: Text(darkMode ? t.dark : t.light),
                  value: darkMode,
                  onChanged: (enabled) => ref
                      .read(sessionProvider.notifier)
                      .setCaregiverThemeMode(
                        enabled ? ThemeMode.dark : ThemeMode.light,
                      ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PersonAvatar(
                    name: (me['display_name'] ?? '?') as String,
                    size: 48,
                  ),
                  title: Text(
                    (me['display_name'] ?? '') as String,
                    style: context.text.titleMedium,
                  ),
                  subtitle: Text((me['email'] ?? '') as String),
                  trailing: OutlinedButton(
                    onPressed: () => _editMe(context, ref, me),
                    child: const Text('Edit'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle('Companion AI (Sarvam)'),
                status.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text(e.toString()),
                  data: (s) {
                    final m = (s as Json)['models'] as Map;
                    Widget row(String key, String name, String fallback) =>
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            s[key] == true
                                ? Icons.check_circle
                                : Icons.remove_circle_outline,
                            color: s[key] == true
                                ? AppColors.green
                                : AppColors.amber,
                          ),
                          title: Text(name),
                          subtitle: Text(
                            s[key] == true
                                ? 'Running'
                                : 'Not running — $fallback',
                          ),
                        );
                    return Column(
                      children: [
                        row(
                          'llm',
                          m['llm'] as String,
                          'answers use recorded facts only, without free conversation',
                        ),
                        row(
                          'stt',
                          m['stt'] as String,
                          'devices use their own speech recognition',
                        ),
                        row(
                          'tts',
                          m['tts'] as String,
                          'devices use their own voice',
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Server'),
                  subtitle: Text(AppConfig.serverSync),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showServerSheet(context),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.language_rounded),
                  title: const Text('App language'),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      for (final (c, n) in [('ta', 'தமிழ்'), ('en', 'English')])
                        ChoiceChip(
                          label: Text(n),
                          selected:
                              ref.watch(
                                sessionProvider.select(
                                  (s) => s.uiLocale.languageCode,
                                ),
                              ) ==
                              c,
                          onSelected: (_) => ref
                              .read(sessionProvider.notifier)
                              .setUiLocale(Locale(c)),
                        ),
                    ],
                  ),
                ),
                if (patient != null && isAdmin(patient))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history_rounded),
                    title: const Text('Audit log'),
                    subtitle: Text(
                      'Every change to ${patient['display_name']}\'s records',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _audit(context, patient),
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.group_add_outlined),
                  title: const Text('Add or join another patient'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/c/new-patient'),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.swap_horiz_rounded),
                  title: const Text('Switch to patient mode on this device'),
                  subtitle: const Text(
                    'You stay signed in; pair this device with a code',
                  ),
                  onTap: () async {
                    await ref
                        .read(sessionProvider.notifier)
                        .leaveToRoleSelect();
                    if (context.mounted) context.go('/role');
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout, color: AppColors.red),
                  title: const Text(
                    'Sign out',
                    style: TextStyle(color: AppColors.red),
                  ),
                  onTap: () async {
                    final refresh = await Secrets.read('cg_refresh');
                    if (refresh != null) {
                      try {
                        await Api.instance.post('/v1/auth/logout', {
                          'refresh_token': refresh,
                        });
                      } catch (_) {}
                    }
                    await ref.read(sessionProvider.notifier).signOutCaregiver();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'AUNiM is an assistive companion and care-coordination tool. It does not diagnose, treat or replace '
            'a caregiver, clinician or emergency service.',
            style: context.text.labelSmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Future<void> _editMe(BuildContext context, WidgetRef ref, Map me) async {
    final name = TextEditingController(
      text: (me['display_name'] ?? '') as String,
    );
    final phone = TextEditingController(text: (me['phone'] ?? '') as String);
    final detailsForm = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Your details'),
        content: Form(
          key: detailsForm,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: phone,
                validator: validateOptionalPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone'),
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
            onPressed: () {
              if (detailsForm.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = await guard(
      context,
      () => Api.instance.patch('/v1/auth/me', {
        'display_name': name.text.trim(),
        'phone': phone.text.trim(),
      }),
    );
    if (r != null) ref.read(sessionProvider.notifier).setCaregiver(r as Json);
  }

  Future<void> _audit(BuildContext context, Json patient) async {
    final rows = await guard(
      context,
      () => Api.instance.get(pp(patient, '/audit-log')),
    ) as List?;
    if (rows == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Audit log'),
        content: SizedBox(
          width: 560,
          height: 480,
          child: ListView(
            children: [
              for (final a in rows.cast<Json>())
                ListTile(
                  dense: true,
                  title: Text(a['action'] as String),
                  subtitle: Text(
                    '${a['actor_kind']} · ${a['target_type']} · ${dateTimeShort(parseUtc(a['at'] as String).toLocal())}',
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
