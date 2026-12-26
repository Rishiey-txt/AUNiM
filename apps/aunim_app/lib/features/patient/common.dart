import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/local_db.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/device_service.dart';

/// Emergency entry point on full-screen patient routes outside the patient shell.
class PatientSosShortcut extends StatelessWidget {
  const PatientSosShortcut({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: PatientTokens.touchMin,
    height: PatientTokens.touchMin,
    child: FilledButton(
      onPressed: () => context.push('/p/sos'),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.red,
        padding: EdgeInsets.zero,
      ),
      child: Text(L10n.of(context).sos),
    ),
  );
}

/// Rebuilds whenever the device store changes (sync, reminders) and re-runs [load].
class DeviceData<T> extends StatefulWidget {
  const DeviceData({super.key, required this.load, required this.builder});
  final Future<T> Function(LocalDb db) load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<DeviceData<T>> createState() => _DeviceDataState<T>();
}

class _DeviceDataState<T> extends State<DeviceData<T>> {
  late Future<T> _f = widget.load(DeviceService.instance.db);

  void _reload() {
    if (mounted) setState(() => _f = widget.load(DeviceService.instance.db));
  }

  @override
  void initState() {
    super.initState();
    DeviceService.instance.addListener(_reload);
  }

  @override
  void dispose() {
    DeviceService.instance.removeListener(_reload);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _f,
    builder: (c, s) {
      if (s.hasError) return ErrorView(s.error!);
      if (!s.hasData) return const LoadingView();
      return widget.builder(c, s.data as T);
    },
  );
}

Future<Json> loadPatient(LocalDb db) async =>
    await db.entity('patient', 'self') ?? <String, dynamic>{};

Future<List<LocalOccurrence>> loadToday(LocalDb db) async {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = start.add(const Duration(days: 1));
  final list = await db.occurrences(
    fromUtcMs: start.toUtc().millisecondsSinceEpoch,
    toUtcMs: end.toUtc().millisecondsSinceEpoch - 1,
  );
  return list.where((o) => !o.cancelled).toList();
}

String occLocalTime(LocalOccurrence o) {
  final local = o.data['scheduled_for_local'] as String?;
  return DateFormat('h:mm a')
      .format(local != null ? DateTime.parse(local) : o.dueUtc.toLocal());
}

IconData occIcon(LocalOccurrence o) {
  final i = (o.data['icon'] ?? o.kind) as String;
  return switch (i) {
    'medication' => Icons.medication_rounded,
    'birthday' => Icons.cake_rounded,
    'anniversary' => Icons.favorite_rounded,
    'visit' => Icons.waving_hand_rounded,
    'appointment' => Icons.local_hospital_rounded,
    'wake' => Icons.wb_sunny_rounded,
    'hygiene' => Icons.shower_rounded,
    'meal' || 'breakfast' || 'lunch' || 'dinner' => Icons.restaurant_rounded,
    'walk' || 'exercise' => Icons.directions_walk_rounded,
    'rest' || 'bedtime' => Icons.bedtime_rounded,
    'family' => Icons.diversity_3_rounded,
    'prayer' => Icons.self_improvement_rounded,
    'water' => Icons.water_drop_rounded,
    'tea' => Icons.emoji_food_beverage_rounded,
    'music' => Icons.music_note_rounded,
    _ => Icons.event_rounded,
  };
}

Color occColor(LocalOccurrence o) => switch (o.kind) {
  'medication' => AppColors.red,
  'event' => AppColors.purple,
  _ => AppColors.blue,
};

/// Patient-facing status words and colours (no editing on the patient side, D6).
(String, Color, IconData) patientStatus(L10n t, LocalOccurrence o) {
  final now = DateTime.now().toUtc();
  return switch (o.displayStatus) {
    'reported_taken' => (
      t.statusTaken,
      AppColors.green,
      Icons.check_circle_rounded,
    ),
    'completed' => (t.statusDone, AppColors.green, Icons.check_circle_rounded),
    'acknowledged' => (
      t.statusOk,
      AppColors.green,
      Icons.check_circle_outline_rounded,
    ),
    'reported_not_taken' => (
      t.statusNotTaken,
      AppColors.amber,
      Icons.remove_circle_outline,
    ),
    'snoozed' => (t.statusSnoozed, AppColors.amber, Icons.snooze_rounded),
    'triggered' => (
      t.statusNow,
      AppColors.orange,
      Icons.notifications_active_rounded,
    ),
    'missed' ||
    'unknown' => (t.statusMissed, Colors.grey, Icons.radio_button_unchecked),
    _ =>
      o.dueUtc.isBefore(now)
          ? (t.statusMissed, Colors.grey, Icons.radio_button_unchecked)
          : (t.statusUpcoming, upcomingGrey, Icons.radio_button_unchecked),
  };
}

const upcomingGrey = Color(0xFF9C8F86);

/// Large tappable tile (>= 64dp) used on the patient home screen.
class BigTile extends StatelessWidget {
  const BigTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AppCard(
    onTap: onTap,
    padding: const EdgeInsets.all(18),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: PatientTokens.touchMin),
      child: LayoutBuilder(
        builder: (_, c) {
          // A full-width tile reads left to right, so long words are never broken in half.
          final row = c.maxWidth >= 260;
          final badge = IconBadge(icon, color: color, size: 58);
          final align = row ? TextAlign.start : TextAlign.center;
          final copy = [
            Text(title, style: context.text.titleLarge, textAlign: align),
            Text(
              subtitle,
              style: context.text.bodyMedium?.copyWith(color: context.inkSoft),
              textAlign: align,
            ),
          ];
          if (!row) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [badge, const SizedBox(height: 10), ...copy],
            );
          }
          return Row(
            children: [
              badge,
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: copy,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

String nowPart() => partOfDay(DateTime.now());
