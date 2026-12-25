import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../l10n/app_localizations.dart';
import 'landing_page.dart' show showServerSheet;

/// Shown once, before the app can be used, until the backend has a working Sarvam API key.
class ConnectPage extends ConsumerStatefulWidget {
  const ConnectPage({super.key});

  @override
  ConsumerState<ConnectPage> createState() => _ConnectPageState();
}

class _ConnectPageState extends ConsumerState<ConnectPage> {
  final _ctrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final key = _ctrl.text.trim();
    if (key.length < 8) {
      setState(() => _error = L10n.of(context).connectError);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.post('/v1/system/sarvam-key', {'api_key': key});
      await ref.read(sessionProvider.notifier).setAiConfigured();
      if (mounted) context.go('/');
    } on ApiError catch (e) {
      setState(() => _error = e.isOffline ? e.message : L10n.of(context).connectError);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AunimLogo(size: 88),
                  const SizedBox(height: 24),
                  Text(t.connectTitle, textAlign: TextAlign.center, style: context.text.headlineSmall?.copyWith(color: AppColors.ink)),
                  const SizedBox(height: 8),
                  Text(t.connectSubtitle, textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: context.inkSoft)),
                  const SizedBox(height: 22),
                  TextField(
                    controller: _ctrl,
                    obscureText: true,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: t.connectHint, errorText: _error),
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                          : Text(t.connectButton),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton(onPressed: () => showServerSheet(context), child: Text(t.connectServerLink)),
                  const SizedBox(height: 8),
                  Text(t.connectDontHaveKey, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: context.inkSoft)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
