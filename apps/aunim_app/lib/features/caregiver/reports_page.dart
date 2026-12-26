import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

/// Reports & insights (reference 17). Everything is a count of recorded events with plain wording (T5.2) —
/// no emotion inference; the label breakdown is of caregiver-chosen observation labels.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key, required this.patient});
  final Json patient;

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(
      apiGet(pp(widget.patient, '/reports/activity?days=$_days')),
    );
    final weekly = ref.watch(apiGet(pp(widget.patient, '/reports/weekly')));
    return CgPage(
      title: 'Reports & insights',
      subtitle: 'Counts of what was recorded. Not a clinical assessment.',
      showHeader: false,
      actions: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 7, label: Text('7 days')),
            ButtonSegment(value: 30, label: Text('30 days')),
            ButtonSegment(value: 90, label: Text('3 months')),
          ],
          selected: {_days},
          onSelectionChanged: (s) => setState(() => _days = s.first),
        ),
      ],
      child: series.when(
        loading: () => const LoadingView(),
        error: (e, _) => ErrorView(e),
        data: (d) {
          final s = d as Json;
          final days = (s['days'] as List).cast<Json>();
          int sum(String k) => days.fold(0, (a, x) => a + (x[k] as int));
          final due = sum('reminders_due');
          final confirmed = sum('confirmed');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardGrid(
                max: 4,
                minWidth: 170,
                children: [
                  StatTile(
                    value: due == 0
                        ? '—'
                        : '${(100 * confirmed / due).round()}%',
                    label: 'Reminders confirmed on device',
                    color: AppColors.green,
                    icon: Icons.task_alt_rounded,
                  ),
                  StatTile(
                    value: '${sum('voice_turns')}',
                    label: 'Voice interactions',
                    color: AppColors.blue,
                    icon: Icons.mic_rounded,
                  ),
                  StatTile(
                    value: '${sum('memory_sessions')}',
                    label: 'Memory views & plays',
                    color: AppColors.purple,
                    icon: Icons.photo_library_rounded,
                  ),
                  StatTile(
                    value: '${sum('missed') + sum('unknown')}',
                    label: 'No response · no info',
                    color: AppColors.red,
                    icon: Icons.report_outlined,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              CardGrid(
                max: 2,
                minWidth: 380,
                children: [
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SectionTitle(
                          'Daily activity',
                          subtitle: 'Confirmed reminders · voice turns · memory views',
                        ),
                        SizedBox(height: 220, child: _LineChart(days: days)),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 14,
                          children: const [
                            _Legend('Confirmed', AppColors.green),
                            _Legend('Voice', AppColors.blue),
                            _Legend('Memories', AppColors.purple),
                          ],
                        ),
                      ],
                    ),
                  ),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SectionTitle(
                          'Observation labels',
                          subtitle: s['observation_label_note'] as String,
                        ),
                        SizedBox(
                          height: 220,
                          child: _Pie(
                            counts: (s['observation_labels'] as Map)
                                .cast<String, dynamic>(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              weekly.when(
                loading: () => const LoadingView(),
                error: (e, _) => ErrorView(e),
                data: (w) => _Weekly(report: w as Json),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: context.text.labelSmall),
    ],
  );
}

class _LineChart extends StatelessWidget {
  const _LineChart({required this.days});
  final List<Json> days;

  @override
  Widget build(BuildContext context) {
    LineChartBarData line(String key, Color c) => LineChartBarData(
      spots: [
        for (var i = 0; i < days.length; i++)
          FlSpot(i.toDouble(), (days[i][key] as int).toDouble()),
      ],
      isCurved: true,
      preventCurveOverShooting: true,
      color: c,
      barWidth: 3,
      dotData: FlDotData(show: days.length <= 14),
      belowBarData: BarAreaData(show: true, color: c.withValues(alpha: 0.08)),
    );
    final step = (days.length / 6).ceil().clamp(1, 30);
    return LineChart(
      LineChartData(
        minY: 0,
        gridData: FlGridData(
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: context.line, strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 30,
              getTitlesWidget: (v, m) =>
                  Text(v.toInt().toString(), style: context.text.labelSmall),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: step.toDouble(),
              getTitlesWidget: (v, m) {
                final i = v.toInt();
                if (i < 0 || i >= days.length) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    DateFormat(days.length <= 7 ? 'EEE' : 'd/M')
                        .format(DateTime.parse(days[i]['date'] as String)),
                    style: context.text.labelSmall,
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          line('confirmed', AppColors.green),
          line('voice_turns', AppColors.blue),
          line('memory_sessions', AppColors.purple),
        ],
      ),
    );
  }
}

class _Pie extends StatelessWidget {
  const _Pie({required this.counts});
  final Map<String, dynamic> counts;

  @override
  Widget build(BuildContext context) {
    final total = counts.values.fold<int>(0, (a, b) => a + (b as int));
    if (total == 0)
      return const EmptyView(
        icon: Icons.donut_large_rounded,
        title: 'No observations in this period',
      );
    return Row(
      children: [
        Expanded(
          child: PieChart(
            PieChartData(
              centerSpaceRadius: 46,
              sectionsSpace: 2,
              sections: [
                for (final e in counts.entries)
                  PieChartSectionData(
                    value: (e.value as int).toDouble(),
                    color: statusStyle(e.key).$2,
                    radius: 34,
                    title: '${e.value}',
                    titleStyle: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in counts.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _Legend(
                  '${statusStyle(e.key).$1} (${e.value})',
                  statusStyle(e.key).$2,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Weekly extends StatelessWidget {
  const _Weekly({required this.report});
  final Json report;

  @override
  Widget build(BuildContext context) {
    final byKind = (report['completion_by_kind'] as Map)
        .cast<String, dynamic>();
    final top = (report['most_viewed_memories'] as List).cast<Json>();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            'Weekly summary · ${report['week']}',
            subtitle: '${report['from_local']} to ${report['to_local']}',
          ),
          if (byKind.isEmpty)
            Text('No reminders this week yet.', style: context.text.bodySmall),
          for (final e in byKind.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      e.key[0].toUpperCase() + e.key.substring(1),
                      style: context.text.titleSmall,
                    ),
                  ),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: ((e.value as Map)['rate_percent'] ?? 0) / 100,
                      minHeight: 10,
                      borderRadius: BorderRadius.circular(6),
                      color: AppColors.green,
                      backgroundColor: context.tint,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${(e.value as Map)['confirmed']}/${(e.value as Map)['total']} confirmed · '
                    '${(e.value as Map)['missed']} no response · ${(e.value as Map)['unknown']} no info',
                    style: context.text.labelSmall,
                  ),
                ],
              ),
            ),
          const Divider(height: 24),
          Text(
            'Conversations: ${(report['conversation'] as Map)['sessions']} sessions, ${(report['conversation'] as Map)['turns']} turns · '
            'SOS: ${report['sos_events']}',
            style: context.text.bodyMedium,
          ),
          if (top.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Most viewed memories: ${top.map((t) => '${t['title']} (${t['count']})').join(', ')}',
              style: context.text.bodyMedium,
            ),
          ],
          const SizedBox(height: 10),
          for (final n in (report['notes'] as List))
            Text('• $n', style: context.text.labelSmall),
        ],
      ),
    );
  }
}
