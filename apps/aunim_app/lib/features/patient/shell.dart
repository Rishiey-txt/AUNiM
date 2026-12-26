import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/solid_surface.dart';
import '../../l10n/app_localizations.dart';
import '../../services/device_service.dart';
import 'family_page.dart';
import 'home_page.dart';
import 'memories_page.dart';
import 'routine_page.dart';
import 'settings_page.dart';
import 'talk_page.dart';
import 'today_page.dart';

/// Patient mode: at most three destinations plus a persistent SOS button (D6, C2). Same placement on every screen.
class PatientShell extends ConsumerStatefulWidget {
  const PatientShell({super.key, required this.section});
  final String section;

  @override
  ConsumerState<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends ConsumerState<PatientShell> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Localised OS notification text for reminders scheduled from this device.
    final t = L10n.of(context);
    final ds = DeviceService.instance;
    ds.reminderTitleMedicine = t.reminderMedicine;
    ds.reminderTitleRoutine = t.reminderRoutine;
    ds.reminderSoonText = (m, title) => t.reminderSoon(m, title);
  }

  int get _index => switch (widget.section) {
    'memories' => 1,
    'today' || 'routine' => 2,
    _ => 0,
  };

  Widget get _page => switch (widget.section) {
    'memories' => const MemoriesPage(),
    'today' => const TodayPage(),
    'routine' => const RoutinePage(),
    'family' => const PatientFamilyPage(),
    'talk' => const TalkPage(),
    'settings' => const PatientSettingsPage(),
    _ => const HomePage(),
  };

  Widget get _pageWithOfflineNotice => Column(
    children: [
      if (widget.section != 'talk') const _OfflineNotice(),
      Expanded(child: _page),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.section == 'home',
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || widget.section == 'home') return;
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/p/home');
        }
      },
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final t = L10n.of(context);
    ref.watch(sessionProvider.select((s) => s.patientLocale));
    final dests = [
      (Icons.home_rounded, t.navHome, '/p/home'),
      (Icons.photo_library_rounded, t.navMemories, '/p/memories'),
      (Icons.today_rounded, t.navToday, '/p/today'),
    ];
    final sos = _SosButton(label: t.sos);
    if (context.isWide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              Container(
                width: 210,
                color: context.cardColor,
                padding: const EdgeInsets.fromLTRB(14, 20, 14, 20),
                child: Column(
                  children: [
                    const Wordmark(size: 22),
                    const SizedBox(height: 28),
                    for (var i = 0; i < dests.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: _index == i
                              ? AppColors.peach
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => context.go(dests[i].$3),
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: PatientTokens.touchMin,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    dests[i].$1,
                                    size: 30,
                                    color: _index == i
                                        ? AppColors.orangeDeep
                                        : context.inkSoft,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      dests[i].$2,
                                      style: context.text.titleMedium,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    sos,
                  ],
                ),
              ),
              VerticalDivider(width: 1, color: context.line),
              Expanded(child: _pageWithOfflineNotice),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: _pageWithOfflineNotice),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(alignment: Alignment.centerRight, child: sos),
          ),
          FloatingNavBar(
            items: [for (final d in dests) (d.$1, d.$2)],
            selected: _index,
            onSelected: (i) => context.go(dests[i].$3),
          ),
        ],
      ),
    );
  }
}

class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: DeviceService.instance,
    builder: (context, _) {
      if (DeviceService.instance.online) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.amber.withValues(alpha: 0.12),
            border: Border.all(color: AppColors.amber.withValues(alpha: 0.28)),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: AppColors.amber,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  L10n.of(context).offlineStatus,
                  style: context.text.bodySmall?.copyWith(
                    color: context.inkSoft,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _SosButton extends StatelessWidget {
  const _SosButton({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'SOS emergency',
    child: SizedBox(
      width: context.isWide ? double.infinity : PatientTokens.touchMin,
      height: context.isWide ? 84 : PatientTokens.touchMin,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.red,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(context.isWide ? 22 : 42),
          ),
          padding: EdgeInsets.zero,
        ),
        onPressed: () => context.push('/p/sos'),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: context.isWide ? 26 : 20,
            letterSpacing: 1,
          ),
        ),
      ),
    ),
  );
}

/// Shared header: greeting + date line + settings gear (PIN-gated).
class PatientHeader extends StatelessWidget {
  const PatientHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.back = false,
    this.trailing,
  });
  final String title;
  final String? subtitle;
  final bool back;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final textScale =
        (context.text.bodyLarge?.fontSize ?? PatientTokens.bodyMin) /
        PatientTokens.bodyMin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: SolidSurface(
        borderRadius: 24,
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: subtitle == null ? 0 : 8,
        ),
        child: Row(
          children: [
            if (back)
              IconButton(
                iconSize: 34,
                constraints: const BoxConstraints(
                  minWidth: PatientTokens.touchMin,
                  minHeight: PatientTokens.touchMin,
                ),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/p/home'),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            Expanded(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: subtitle == null ? 0 : 60,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: subtitle == null
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.text.headlineLarge?.copyWith(
                        fontSize: PatientTokens.headerTitle * textScale,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: context.text.bodySmall?.copyWith(
                          color: context.inkSoft,
                          fontSize: PatientTokens.headerSubtitle * textScale,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ?trailing,
            IconButton(
              iconSize: 30,
              tooltip: L10n.of(context).settings,
              constraints: const BoxConstraints(
                minWidth: PatientTokens.touchMin,
                minHeight: PatientTokens.touchMin,
              ),
              onPressed: () => context.go('/p/settings'),
              icon: Icon(Icons.settings_outlined, color: context.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}
