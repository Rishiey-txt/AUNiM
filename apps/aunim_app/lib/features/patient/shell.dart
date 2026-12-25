import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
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

  @override
  Widget build(BuildContext context) {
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
          child: Row(children: [
            Container(
              width: 210,
              color: context.cardColor,
              padding: const EdgeInsets.fromLTRB(14, 20, 14, 20),
              child: Column(children: [
                const Wordmark(size: 22),
                const SizedBox(height: 28),
                for (var i = 0; i < dests.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: _index == i ? AppColors.peach : Colors.transparent,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => context.go(dests[i].$3),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: PatientTokens.touchMin),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(children: [
                            Icon(dests[i].$1, size: 30, color: _index == i ? AppColors.orangeDeep : context.inkSoft),
                            const SizedBox(width: 12),
                            Expanded(child: Text(dests[i].$2, style: context.text.titleMedium)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                const Spacer(),
                sos,
              ]),
            ),
            VerticalDivider(width: 1, color: context.line),
            Expanded(child: _page),
          ]),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: _page),
      floatingActionButton: widget.section == 'talk' ? null : sos,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: NavigationBar(
        height: 74,
        selectedIndex: _index,
        backgroundColor: context.cardColor,
        onDestinationSelected: (i) => context.go(dests[i].$3),
        destinations: [
          for (final d in dests)
            NavigationDestination(icon: Icon(d.$1, size: 32), label: d.$2),
        ],
      ),
    );
  }
}

class _SosButton extends StatelessWidget {
  const _SosButton({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'SOS emergency',
        child: SizedBox(
          width: context.isWide ? double.infinity : 84,
          height: 84,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.red,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.isWide ? 22 : 42)),
              padding: EdgeInsets.zero,
            ),
            onPressed: () => context.push('/p/sos'),
            child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 26, letterSpacing: 1)),
          ),
        ),
      );
}

/// Shared header: greeting + date line + settings gear (PIN-gated).
class PatientHeader extends StatelessWidget {
  const PatientHeader({super.key, required this.title, this.subtitle, this.back = false, this.trailing});
  final String title;
  final String? subtitle;
  final bool back;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(children: [
          if (back)
            IconButton(
              iconSize: 34,
              constraints: const BoxConstraints(minWidth: PatientTokens.touchMin, minHeight: PatientTokens.touchMin),
              onPressed: () => context.canPop() ? context.pop() : context.go('/p/home'),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.text.headlineLarge),
              if (subtitle != null) Text(subtitle!, style: context.text.bodyLarge?.copyWith(color: context.inkSoft)),
            ]),
          ),
          ?trailing,
          ListenableBuilder(
            listenable: DeviceService.instance,
            builder: (_, _) => DeviceService.instance.online
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Icon(Icons.cloud_off_rounded, color: context.inkSoft, size: 28),
                  ),
          ),
          IconButton(
            iconSize: 30,
            tooltip: L10n.of(context).settings,
            constraints: const BoxConstraints(minWidth: PatientTokens.touchMin, minHeight: PatientTokens.touchMin),
            onPressed: () => context.go('/p/settings'),
            icon: Icon(Icons.settings_outlined, color: context.inkSoft),
          ),
        ]),
      );
}
