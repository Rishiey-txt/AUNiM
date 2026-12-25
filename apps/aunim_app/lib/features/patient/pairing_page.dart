import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/notifications.dart';
import '../onboarding/landing_page.dart';

/// Pair this install as the patient's device with a caregiver-issued code (T1.5). No patient password exists.
class PairingPage extends ConsumerStatefulWidget {
  const PairingPage({super.key});

  @override
  ConsumerState<PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends ConsumerState<PairingPage> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<String?> _model() async {
    try {
      final info = DeviceInfoPlugin();
      if (kIsWeb) return (await info.webBrowserInfo).browserName.name;
      return switch (defaultTargetPlatform) {
        TargetPlatform.android => (await info.androidInfo).model,
        TargetPlatform.iOS => (await info.iosInfo).utsname.machine,
        TargetPlatform.macOS => (await info.macOsInfo).model,
        TargetPlatform.windows => (await info.windowsInfo).computerName,
        TargetPlatform.linux => (await info.linuxInfo).prettyName,
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  Future<void> _pair() async {
    final code = _code.text.replaceAll(RegExp(r'\D'), '');
    if (code.length < 6) return setState(() => _error = 'Enter the 8-digit code');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final model = await _model();
      String? version;
      try {
        version = (await PackageInfo.fromPlatform()).version;
      } catch (_) {}
      final res = await Api.instance.post('/v1/devices/pair', {
        'code': code,
        'platform': AppConfig.platformName(),
        'model': model,
        'app_version': version,
        'name': model,
      }) as Json;
      // Reminder setup: notifications (and exact alarms / full-screen on Android) and the microphone.
      // On Android 12+ requesting the exact-alarm permission jumps straight to a system settings screen
      // with no explanation, which is disorienting; tell the patient what to expect first.
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android && mounted) await _explainAlarmPermission();
      await OsNotifications.instance.requestPermissions();
      await AudioService.instance.micPermission();
      await ref.read(sessionProvider.notifier).devicePaired(res);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _explainAlarmPermission() async {
    final t = L10n.of(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(t.alarmPermissionTitle),
        content: Text(t.alarmPermissionBody),
        actions: [FilledButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(t.alarmPermissionButton))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/role')),
        actions: [IconButton(icon: const Icon(Icons.dns_outlined), onPressed: () => showServerSheet(context))],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: MaxWidth(
          max: 520,
          child: Column(children: [
            const AunimLogo(size: 84),
            const SizedBox(height: 18),
            Text(t.pairTitle, style: context.text.headlineMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(t.pairBody, style: context.text.bodyLarge?.copyWith(color: context.inkSoft), textAlign: TextAlign.center),
            const SizedBox(height: 26),
            TextField(
              controller: _code,
              autofocus: true,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
              style: context.text.displayMedium?.copyWith(letterSpacing: 10),
              decoration: InputDecoration(hintText: '••••••••', hintStyle: TextStyle(color: context.inkSoft.withValues(alpha: 0.4), letterSpacing: 6), labelText: t.pairingCode),
              onSubmitted: (_) => _pair(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _pair,
                child: _busy ? const CircularProgressIndicator(color: Colors.white) : Text(t.pairButton),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
