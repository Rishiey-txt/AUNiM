import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';

/// The very first screen: picks the language for the whole app's on-screen text (not voice).
class LaunchLanguagePage extends ConsumerWidget {
  const LaunchLanguagePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AunimLogo(size: 96),
                  const SizedBox(height: 28),
                  // Shown before any language is chosen, so this one screen stays bilingual.
                  Text(
                    'உங்கள் மொழியைத் தேர்ந்தெடுக்கவும்',
                    textAlign: TextAlign.center,
                    style: context.text.headlineSmall?.copyWith(color: AppColors.ink),
                  ),
                  Text(
                    'Choose your language',
                    textAlign: TextAlign.center,
                    style: context.text.titleMedium?.copyWith(color: context.inkSoft),
                  ),
                  const SizedBox(height: 28),
                  _choice(context, ref, label: 'தமிழ்', locale: const Locale('ta')),
                  const SizedBox(height: 14),
                  _choice(context, ref, label: 'English', locale: const Locale('en')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(BuildContext context, WidgetRef ref, {required String label, required Locale locale}) {
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: FilledButton(
        onPressed: () async {
          await ref.read(sessionProvider.notifier).setUiLocale(locale);
          if (context.mounted) context.go('/');
        },
        child: Text(label, style: const TextStyle(fontSize: 22)),
      ),
    );
  }
}
