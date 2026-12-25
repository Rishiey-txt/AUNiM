import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';

class LandingPage extends ConsumerWidget {
  const LandingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = L10n.of(context);
    final revoked = ref.watch(sessionProvider.select((s) => s.revokedNotice));
    final wide = context.width >= 860;
    // Short phones need tighter spacing so the whole opening screen fits without scrolling.
    final short = MediaQuery.sizeOf(context).height < 720;
    final hero = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${t.landingHeroLine1}\n'),
              TextSpan(
                text: t.landingHeroLine2,
                style: TextStyle(
                  color: AppColors.orangeDeep,
                  fontSize: wide ? 46 : 36,
                ),
              ),
            ],
          ),
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: context.text.displayMedium?.copyWith(
            color: AppColors.ink,
            fontSize: wide ? 46 : 34,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(
            t.landingHeroBody,
            textAlign: wide ? TextAlign.start : TextAlign.center,
            style: context.text.bodyLarge?.copyWith(
              color: AppColors.ink,
              fontSize: 20,
            ),
          ),
        ),
        const SizedBox(height: 26),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            FilledButton(
              onPressed: () => context.go('/role'),
              child: Text(t.landingGetStarted),
            ),
            OutlinedButton(
              onPressed: () => _about(context),
              child: Text(t.landingLearnMore),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text(
          t.landingVoiceLanguages,
          style: context.text.labelMedium?.copyWith(color: context.inkSoft),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Container(
          color: AppColors.cream,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
                child: Row(
                  children: [
                    const Wordmark(size: 22),
                    const Spacer(),
                    if (wide) ...[
                      for (final label in [
                        t.landingNavVoice,
                        t.landingNavMemories,
                        t.landingNavReminders,
                        t.landingNavCare,
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            label,
                            style: context.text.labelLarge?.copyWith(
                              color: context.inkSoft,
                            ),
                          ),
                        ),
                      const SizedBox(width: 10),
                    ],
                    IconButton(
                      tooltip: t.connectServerLink,
                      icon: const Icon(Icons.dns_outlined),
                      onPressed: () => showServerSheet(context),
                    ),
                  ],
                ),
              ),
              if (revoked)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: AppCard(
                    color: AppColors.amberSoft,
                    child: Row(
                      children: [
                        const Icon(Icons.link_off, color: AppColors.amber),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(t.landingRevokedNotice),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(sessionProvider.notifier)
                              .clearRevokedNotice(),
                          child: Text(t.landingOk),
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: MaxWidth(
                    max: 1100,
                    child: wide
                        ? Row(
                            children: [
                              Expanded(child: hero),
                              const SizedBox(width: 30),
                              const Expanded(
                                child: Center(child: AunimLogo(size: 230)),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              SizedBox(height: short ? 4 : 48),
                              AunimLogo(size: short ? 96 : 128),
                              SizedBox(height: short ? 24 : 48),
                              hero,
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _about(BuildContext context) {
    final t = L10n.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.landingAboutTitle, style: c.text.headlineSmall),
            const SizedBox(height: 14),
            for (final (icon, title, body) in [
              (
                Icons.mic_rounded,
                t.landingAboutVoiceTitle,
                t.landingAboutVoiceBody,
              ),
              (
                Icons.alarm_on_rounded,
                t.landingAboutRemindersTitle,
                t.landingAboutRemindersBody,
              ),
              (
                Icons.photo_library_rounded,
                t.landingAboutMemoriesTitle,
                t.landingAboutMemoriesBody,
              ),
              (
                Icons.sos_rounded,
                t.landingAboutSosTitle,
                t.landingAboutSosBody,
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconBadge(icon),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: c.text.titleMedium),
                          Text(
                            body,
                            style: c.text.bodyMedium?.copyWith(
                              color: c.inkSoft,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              t.landingAboutDisclaimer,
              style: c.text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showServerSheet(BuildContext context) async {
  final ctrl = TextEditingController(text: AppConfig.serverSync);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(c).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L10n.of(c).serverSheetTitle, style: c.text.titleLarge),
          const SizedBox(height: 6),
          Text(
            L10n.of(c).serverSheetBody,
            style: c.text.bodySmall,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: ctrl,
            decoration: InputDecoration(labelText: L10n.of(c).serverSheetLabel),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              TextButton(
                onPressed: () => ctrl.text = AppConfig.defaultServer(),
                child: Text(L10n.of(c).serverSheetReset),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  await AppConfig.setServer(ctrl.text);
                  if (c.mounted) Navigator.pop(c);
                },
                child: Text(L10n.of(c).serverSheetSave),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
