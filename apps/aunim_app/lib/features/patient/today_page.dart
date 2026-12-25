import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/local_db.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import 'common.dart';
import 'shell.dart';

/// Today (reference 5): vertical timeline of today's items with status; no editing (D6).
class TodayPage extends StatelessWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return DeviceData<List<LocalOccurrence>>(
      load: loadToday,
      builder: (context, items) => ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PatientHeader(
            title: t.navToday,
            subtitle: DateFormat('EEEE, d MMM yyyy').format(DateTime.now()),
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: EmptyView(
                icon: Icons.event_available_rounded,
                title: t.nothingToday,
              ),
            ),
          for (final o in items)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: OccurrenceRow(o: o),
            ),
        ],
      ),
    );
  }
}

class OccurrenceRow extends StatelessWidget {
  const OccurrenceRow({super.key, required this.o});
  final LocalOccurrence o;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final (label, color, icon) = patientStatus(t, o);
    final done = color == AppColors.green;
    return AppCard(
      color: done
          ? AppColors.greenSoft.withValues(alpha: context.isDark ? 0.1 : 1)
          : null,
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: PatientTokens.touchMin),
        child: Row(
          children: [
            IconBadge(occIcon(o), color: occColor(o), size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    occLocalTime(o),
                    style: context.text.titleMedium?.copyWith(
                      color: AppColors.orangeDeep,
                    ),
                  ),
                  Text(o.title, style: context.text.titleLarge),
                  if (o.isMedication && o.data['dosage_text'] != null)
                    Text(
                      o.data['dosage_text'] as String,
                      style: context.text.bodyLarge?.copyWith(
                        color: context.inkSoft,
                      ),
                    ),
                  if (!o.isMedication && o.data['detail'] != null)
                    Text(
                      o.data['detail'] as String,
                      style: context.text.bodyLarge?.copyWith(
                        color: context.inkSoft,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              children: [
                Icon(icon, color: color, size: 40),
                Text(
                  label,
                  style: context.text.labelLarge?.copyWith(color: color),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
