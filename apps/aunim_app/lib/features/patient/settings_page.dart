import '../../core/conversation_languages.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/device_service.dart';
import '../../services/notifications.dart';
import 'shell.dart';

/// Patient settings (reference 10). Nothing here is reachable without the caregiver PIN (T1.6 #4).
class PatientSettingsPage extends ConsumerStatefulWidget {
  const PatientSettingsPage({super.key});

  @override
  ConsumerState<PatientSettingsPage> createState() =>
      _PatientSettingsPageState();
}

class _PatientSettingsPageState extends ConsumerState<PatientSettingsPage> {
  bool _unlocked = false;
  bool _checking = false;
  String? _error;
  final _pin = TextEditingController();
  Json? _health;

  Future<void> _unlock() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final r = await Api.instance.post('/v1/device/settings-pin/verify', {
        'pin': _pin.text,
      }, true) as Json;
      if (r['ok'] == true) {
        _health = await DeviceService.instance.health();
        setState(() => _unlocked = true);
      } else {
        setState(() => _error = L10n.of(context).wrongPin);
      }
    } on ApiError catch (e) {
      setState(
        () => _error = e.isOffline ? e.message : L10n.of(context).wrongPin,
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    if (!_unlocked) {
      return ListView(
        children: [
          PatientHeader(title: t.settings, back: true),
          Padding(
            padding: const EdgeInsets.all(24),
            child: MaxWidth(
              max: 420,
              child: AppCard(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(
                      Icons.lock_rounded,
                      size: 56,
                      color: AppColors.orange,
                    ),
                    const SizedBox(height: 12),
                    Text(t.enterPin, style: context.text.headlineSmall),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _pin,
                      obscureText: true,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(8),
                      ],
                      style: context.text.headlineMedium?.copyWith(
                        letterSpacing: 8,
                      ),
                      onSubmitted: (_) => _unlock(),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.red,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _checking ? null : _unlock,
                        child: const Icon(Icons.lock_open),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }
    final s = ref.watch(sessionProvider);
    final lang = langCode(s.patientLocale);
    Widget tile(IconData icon, String title, Widget trailing) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconBadge(icon, size: 48),
                const SizedBox(width: 14),
                Expanded(child: Text(title, style: context.text.titleLarge)),
              ],
            ),
            const SizedBox(height: 12),
            trailing,
          ],
        ),
      ),
    );
    final h = _health ?? {};
    return ListView(
      padding: const EdgeInsets.only(bottom: 40),
      children: [
        PatientHeader(title: t.settings, back: true),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: MaxWidth(
            max: 900,
            child: Column(
              children: [
                tile(
                  Icons.language_rounded,
                  'App language',
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (c, n) in [('ta', 'தமிழ்'), ('en', 'English')])
                        ChoiceChip(
                          label: Text(n),
                          selected: s.uiLocale.languageCode == c,
                          onSelected: (_) => ref
                              .read(sessionProvider.notifier)
                              .setUiLocale(Locale(c)),
                        ),
                    ],
                  ),
                ),
                tile(
                  Icons.translate_rounded,
                  t.language,
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (c, n) in conversationLanguages.entries.map(
                        (e) => (e.key, e.value),
                      ))
                        ChoiceChip(
                          label: Text(n),
                          selected: lang == c,
                          onSelected: (_) => ref
                              .read(sessionProvider.notifier)
                              .setPatientPrefs(lang: c),
                        ),
                    ],
                  ),
                ),
                tile(
                  Icons.text_fields_rounded,
                  t.textSize,
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(t.large),
                        selected: s.textScale == 1.0,
                        onSelected: (_) => ref
                            .read(sessionProvider.notifier)
                            .setPatientPrefs(textScale: 1.0),
                      ),
                      ChoiceChip(
                        label: Text(t.extraLarge),
                        selected: s.textScale > 1.0,
                        onSelected: (_) => ref
                            .read(sessionProvider.notifier)
                            .setPatientPrefs(textScale: 1.2),
                      ),
                    ],
                  ),
                ),
                tile(
                  Icons.notifications_active_rounded,
                  t.reminderHealth,
                  FilledButton(
                    onPressed: () async {
                      await OsNotifications.instance.requestPermissions();
                      final nh = await DeviceService.instance.health();
                      await DeviceService.instance.sync();
                      setState(() => _health = nh);
                    },
                    child: const Icon(Icons.refresh),
                  ),
                ),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final e in h.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Icon(
                                e.value == false
                                    ? Icons.error_outline
                                    : Icons.check_circle_outline,
                                color: e.value == false
                                    ? AppColors.red
                                    : AppColors.green,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  e.key.replaceAll('_', ' '),
                                  style: context.text.bodyMedium,
                                ),
                              ),
                              Text(
                                '${e.value}',
                                style: context.text.labelMedium,
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        'Last sync: ${DeviceService.instance.lastSync ?? '—'}',
                        style: context.text.labelSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    side: const BorderSide(color: AppColors.red),
                  ),
                  icon: const Icon(Icons.link_off),
                  label: Text(t.disconnectDevice),
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      t.disconnectDevice,
                      'Local patient data on this device will be erased.',
                      danger: true,
                    ))
                      return;
                    await DeviceService.instance.wipe();
                    await ref.read(sessionProvider.notifier).deviceUnpaired();
                    if (context.mounted) context.go('/');
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
