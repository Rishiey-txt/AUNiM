import 'package:flutter/material.dart';

import '../../core/local_db.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/device_service.dart';
import 'common.dart';
import 'shell.dart';

/// Daily routine (reference 9). The patient may tick a routine item once its time has come — recorded as
/// `completed` device evidence, never for medication (which needs the reminder's yes/no).
class RoutinePage extends StatelessWidget {
  const RoutinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return DeviceData<List<LocalOccurrence>>(
      load: (db) async =>
          (await loadToday(db)).where((o) => o.kind == 'routine').toList(),
      builder: (context, items) => ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PatientHeader(
            title: t.dailyRoutine,
            subtitle: t.routineSub,
            back: true,
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyView(
                icon: Icons.checklist_rounded,
                title: t.nothingToday,
              ),
            ),
          for (final o in items)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _RoutineRow(o: o),
            ),
        ],
      ),
    );
  }
}

class _RoutineRow extends StatelessWidget {
  const _RoutineRow({required this.o});
  final LocalOccurrence o;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final done =
        o.displayStatus == 'completed' || o.displayStatus == 'acknowledged';
    final canTick =
        !done &&
        !o.cancelled &&
        DateTime.now().toUtc().isAfter(
          o.dueUtc.subtract(const Duration(minutes: 30)),
        );
    final steps = ((o.data['steps'] as List?) ?? [])
        .map((s) => (s as Map)['text'] as String)
        .toList();
    return AppCard(
      padding: const EdgeInsets.all(16),
      onTap: canTick ? () => DeviceService.instance.complete(o.id) : null,
      child: Row(
        children: [
          IconBadge(occIcon(o), color: AppColors.blue, size: 56),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(o.title, style: context.text.titleLarge),
                Text(
                  occLocalTime(o),
                  style: context.text.bodyLarge?.copyWith(
                    color: context.inkSoft,
                  ),
                ),
                for (var i = 0; i < steps.length; i++)
                  Text('${i + 1}. ${steps[i]}', style: context.text.bodyLarge),
              ],
            ),
          ),
          Icon(
            done
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            size: 48,
            color: done
                ? AppColors.green
                : (canTick ? AppColors.orange : context.line),
          ),
          if (done)
            Text(
              t.statusDone,
              style: context.text.labelLarge?.copyWith(color: AppColors.green),
            ),
        ],
      ),
    );
  }
}
