import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/solid_surface.dart';
import '../../services/caregiver_inbox.dart';
import 'activity_page.dart';
import 'alerts_page.dart';
import 'dashboard_page.dart';
import 'devices_page.dart';
import 'family_page.dart';
import 'medication_page.dart';
import 'memory_vault_page.dart';
import 'new_patient_page.dart';
import 'observations_page.dart';
import 'patient_page.dart';
import 'providers.dart';
import 'reports_page.dart';
import 'schedule_page.dart';
import 'settings_page.dart';

class _Nav {
  const _Nav(this.id, this.label, this.icon);
  final String id;
  final String label;
  final IconData icon;
}

const _nav = [
  _Nav('dashboard', 'Dashboard', Icons.space_dashboard_rounded),
  _Nav('patient', 'Patient', Icons.person_rounded),
  _Nav('schedule', 'Schedule', Icons.calendar_month_rounded),
  _Nav('medication', 'Medication', Icons.medication_rounded),
  _Nav('memories', 'Memories', Icons.photo_library_rounded),
  _Nav('family', 'Family', Icons.diversity_3_rounded),
  _Nav('activity', 'Daily Timeline', Icons.timeline_rounded),
  _Nav('observations', 'Care Notes', Icons.visibility_rounded),
  _Nav('reports', 'Care Summary', Icons.insights_rounded),
  _Nav('devices', 'Devices', Icons.devices_other_rounded),
  _Nav('alerts', 'Alerts', Icons.notifications_active_rounded),
  _Nav('settings', 'Settings', Icons.settings_rounded),
];

class CaregiverShell extends ConsumerStatefulWidget {
  const CaregiverShell({super.key, required this.section});
  final String section;

  @override
  ConsumerState<CaregiverShell> createState() => _CaregiverShellState();
}

class _CaregiverShellState extends ConsumerState<CaregiverShell> {
  StreamSubscription<Json>? _sub;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    // Device events (reminder answers, SOS, memory views) arrive continuously; keep visible data fresh.
    _refresh = Timer.periodic(
      const Duration(seconds: 20),
      (_) => ref.invalidate(apiGet),
    );
    _sub = CaregiverInbox.instance.incoming.listen((n) {
      if (!mounted) return;
      final sos = n['kind'] == 'sos';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: sos ? AppColors.red : AppColors.ink,
          duration: Duration(seconds: sos ? 12 : 6),
          content: Text('${n['title']}'),
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () => context.go('/c/alerts'),
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  Widget _page(Json patient) => switch (widget.section) {
    'patient' => PatientPage(key: ValueKey(patient['id']), patient: patient),
    'schedule' => SchedulePage(patient: patient),
    'medication' => MedicationPage(patient: patient),
    'memories' => MemoryVaultPage(patient: patient),
    'family' => FamilyPage(patient: patient),
    'activity' => ActivityPage(patient: patient),
    'observations' => ObservationsPage(patient: patient),
    'reports' => ReportsPage(patient: patient),
    'devices' => DevicesPage(patient: patient),
    'alerts' => AlertsPage(patient: patient),
    'settings' => const CaregiverSettingsPage(),
    'new-patient' => const NewPatientPage(),
    _ => DashboardPage(patient: patient),
  };

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.section == 'dashboard',
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || widget.section == 'dashboard') return;
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/c/dashboard');
        }
      },
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final current = ref.watch(currentPatientProvider);
    final wide = context.isWide;
    final body = current.when(
      loading: () => const LoadingView(),
      error: (e, _) =>
          ErrorView(e, onRetry: () => ref.invalidate(patientsProvider)),
      data: (p) => p == null || widget.section == 'new-patient'
          ? (widget.section == 'settings'
                ? const CaregiverSettingsPage()
                : const NewPatientPage())
          : _page(p),
    );
    final sidebar = _Sidebar(
      section: widget.section,
      onSelect: (id) => context.go('/c/$id'),
    );
    return Scaffold(
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 12, 12, 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: sidebar,
                  ),
                ),
              ),
            ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide) SizedBox(width: 232, child: sidebar),
            if (wide) VerticalDivider(width: 1, color: context.line),
            Expanded(
              child: Column(
                children: [
                  _TopBar(showMenu: !wide),
                  const _SosBanner(),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.section, required this.onSelect});
  final String section;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SolidSurface(
      borderRadius: 0,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 6, bottom: 22),
            child: Wordmark(size: 20),
          ),
          for (final n in _nav)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: section == n.id ? AppColors.peach : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
                      Navigator.pop(context);
                    }
                    onSelect(n.id);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          n.icon,
                          size: 20,
                          color: section == n.id
                              ? AppColors.orangeDeep
                              : context.inkSoft,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          n.label,
                          style: context.text.labelLarge?.copyWith(
                            color: section == n.id
                                ? AppColors.orangeDeep
                                : null,
                            fontWeight: section == n.id
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                        if (n.id == 'alerts') ...[
                          const Spacer(),
                          const _UnreadDot(),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _UnreadDot extends StatelessWidget {
  const _UnreadDot();
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: CaregiverInbox.instance,
    builder: (_, _) {
      final n = CaregiverInbox.instance.unread;
      if (n == 0) return const SizedBox.shrink();
      return StatusChip('$n', color: AppColors.red);
    },
  );
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.showMenu});
  final bool showMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patients = ref.watch(patientsProvider).value ?? const [];
    final current = ref.watch(currentPatientProvider).value;
    final me = ref.watch(sessionProvider.select((s) => s.caregiver));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 14, 6),
      child: SolidSurface(
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            if (showMenu)
              Builder(
                builder: (c) => IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(c).openDrawer(),
                ),
              ),
            const SizedBox(width: 6),
            if (current != null)
              PopupMenuButton<String>(
                tooltip: 'Switch patient',
                onSelected: (id) {
                  if (id == '__new') {
                    context.go('/c/new-patient');
                  } else {
                    ref.read(sessionProvider.notifier).selectPatient(id);
                  }
                },
                itemBuilder: (_) => [
                  for (final p in patients)
                    PopupMenuItem(
                      value: p['id'] as String,
                      child: Text('${p['display_name']}  ·  ${p['role']}'),
                    ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: '__new',
                    child: Text('+ Add or join another patient'),
                  ),
                ],
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PersonAvatar(
                      name: current['display_name'] as String,
                      photoUrl:
                          (current['photo'] as Map?)?['thumb_url'] as String?,
                      size: 34,
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current['display_name'] as String,
                          style: context.text.titleSmall,
                        ),
                        Text(
                          current['role'] == 'viewer'
                              ? 'View only'
                              : 'Caring for',
                          style: context.text.labelSmall,
                        ),
                      ],
                    ),
                    const Icon(Icons.expand_more, size: 20),
                  ],
                ),
              ),
            const Spacer(),
            ListenableBuilder(
              listenable: CaregiverInbox.instance,
              builder: (_, _) => IconButton(
                tooltip: 'Alerts',
                onPressed: () => context.go('/c/alerts'),
                icon: Badge(
                  isLabelVisible: CaregiverInbox.instance.unread > 0,
                  label: Text('${CaregiverInbox.instance.unread}'),
                  child: const Icon(Icons.notifications_none_rounded),
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(30),
              onTap: () => context.go('/c/settings'),
              child: PersonAvatar(
                name: (me?['display_name'] ?? '?') as String,
                size: 36,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// SOS inbox at the top whenever an SOS is active (D6).
class _SosBanner extends StatelessWidget {
  const _SosBanner();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CaregiverInbox.instance,
      builder: (context, _) {
        final active = CaregiverInbox.instance.activeSos;
        if (active.isEmpty) return const SizedBox.shrink();
        final e = active.first;
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Material(
            color: AppColors.red,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.go('/c/alerts'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(
                      Icons.sos_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${e['patient_name']} requested help · ${e['status']}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.red,
                      ),
                      onPressed: () async {
                        await guard(
                          context,
                          () => Api.instance.post(
                            '/v1/patients/${e['patient_id']}/sos-events/${e['id']}/acknowledge',
                          ),
                          success: 'Acknowledged — the patient\'s device will show that you are responding.',
                        );
                        await CaregiverInbox.instance.poll();
                      },
                      child: const Text('I\'m responding'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Standard page scaffold for caregiver sections.
class CgPage extends StatelessWidget {
  const CgPage({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.child,
    this.scroll = true,
    this.showHeader = true,
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget child;
  final bool scroll;
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 14),
      child: SolidSurface(
        borderRadius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 10,
          spacing: 10,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: context.text.headlineSmall),
                if (subtitle != null)
                  Text(subtitle!, style: context.text.bodySmall),
              ],
            ),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ),
      ),
    );
    final footer = actions.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Align(
              alignment: Alignment.center,
              child: Wrap(spacing: 8, runSpacing: 8, children: actions),
            ),
          );
    if (!scroll) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showHeader) header,
          Expanded(child: child),
          if (!showHeader && footer != null) footer,
        ],
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 32),
      child: MaxWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showHeader) header,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: child,
            ),
            if (!showHeader && footer != null) footer,
          ],
        ),
      ),
    );
  }
}

/// Responsive grid of cards: 1 column on phones, up to [max] on wide screens.
class CardGrid extends StatelessWidget {
  const CardGrid({
    super.key,
    required this.children,
    this.max = 3,
    this.minWidth = 300,
    this.spacing = 14,
  });
  final List<Widget> children;
  final int max;
  final double minWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) {
      final cols = (c.maxWidth / minWidth).floor().clamp(1, max);
      final w = (c.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [for (final ch in children) SizedBox(width: w, child: ch)],
      );
    },
  );
}
