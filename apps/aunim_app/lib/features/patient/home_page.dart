import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/local_db.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../core/util.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/liquid_glass.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/device_service.dart';
import 'common.dart';
import 'shell.dart';

/// Patient home (reference 3): greeting + orientation line, one big Talk action, next reminder, simple tiles.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _orientation());
  }

  /// Orientation announcement (C2): once per part of day, spoken in the patient's language.
  Future<void> _orientation() async {
    final db = DeviceService.instance.db;
    final key =
        '${DateFormat('yyyy-MM-dd').format(DateTime.now())}:${nowPart()}';
    if (await db.getKv('orientation_spoken') == key || !mounted) return;
    await db.setKv('orientation_spoken', key);
    final lang = langCode(ref.read(sessionProvider).patientLocale);
    final patient = await loadPatient(db);
    final speed = (patient['speech_rate'] ?? 'slow') as String;
    try {
      final r = await Api.instance.get(
        '/v1/conversation/orientation',
        query: {'lang': lang},
        device: true,
      ) as Json;
      await AudioService.instance.playSegments(
        r['segments'] as List,
        speed: speed,
      );
    } on ApiError {
      if (!mounted) return;
      final t = L10n.of(context);
      final now = DateTime.now();
      final name =
          (patient['preferred_name'] ?? patient['display_name'] ?? '')
              as String;
      final line =
          '${t.greeting(nowPart(), name)}. ${t.weekdayPart(weekdayKeys[now.weekday - 1], nowPart())}.';
      await AudioService.instance.speakDevice(line, 'en-IN', speed: speed);
    }
    await DeviceService.instance.record('activity.orientation_played', {});
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final now = DateTime.now();
    return DeviceData<(Json, List<LocalOccurrence>, int, List<Json>)>(
      load: (db) async => (
        await loadPatient(db),
        await loadToday(db),
        (await db.entities('memories')).length,
        await db.entities('family'),
      ),
      builder: (context, data) {
        final (patient, today, memCount, family) = data;
        final quickCall = family
            .where(
              (person) =>
                  person['is_quick_call'] == true && person['phone'] != null,
            )
            .firstOrNull;
        final name =
            (patient['preferred_name'] ?? patient['display_name'] ?? '')
                as String;
        final upcoming = today.where(
          (o) =>
              !o.resolved &&
              o.dueUtc.isAfter(
                DateTime.now().toUtc().subtract(const Duration(minutes: 30)),
              ),
        );
        final next = upcoming.isEmpty ? null : upcoming.first;
        final left = today
            .where((o) => !o.resolved && o.displayStatus != 'missed')
            .length;
        final talk = _TalkCard(onTap: () => context.go('/p/talk'));
        final nextCard = _NextCard(
          next: next,
          onViewAll: () => context.go('/p/today'),
        );
        final tiles = [
          BigTile(
            icon: Icons.event_note_rounded,
            title: t.todaysPlan,
            subtitle: t.itemsLeft(left),
            color: AppColors.blue,
            onTap: () => context.go('/p/today'),
          ),
          BigTile(
            icon: Icons.photo_library_rounded,
            title: t.navMemories,
            subtitle: memCount == 0 ? t.noMemoriesYet : t.viewPhotos,
            color: AppColors.green,
            onTap: () => context.go('/p/memories'),
          ),
          BigTile(
            icon: Icons.diversity_3_rounded,
            title: t.family,
            subtitle: quickCall?['name'] as String? ?? t.talkToFamily,
            color: AppColors.red,
            onTap: () async {
              if (quickCall == null) {
                context.go('/p/family');
                return;
              }
              final name = quickCall['name'] as String;
              if (!await confirm(
                context,
                t.call,
                name,
                ok: t.call,
                cancel: t.cancel,
              )) {
                return;
              }
              await launchUrl(
                Uri(
                  scheme: 'tel',
                  path: (quickCall['phone'] as String).replaceAll(' ', ''),
                ),
              );
            },
          ),
        ];
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PatientHeader(
              title: t.greeting(nowPart(), name),
              subtitle:
                  '${t.weekdayPart(weekdayKeys[now.weekday - 1], nowPart())} · ${DateFormat('d MMM yyyy').format(now)}',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LayoutBuilder(
                builder: (_, c) {
                  // Phones get a single reading path. Tablets and desktop can pair the two
                  // most important blocks without forcing a phone layout to stretch.
                  final wide = c.maxWidth >= 720;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide)
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 3, child: talk),
                              const SizedBox(width: 16),
                              Expanded(flex: 2, child: nextCard),
                            ],
                          ),
                        )
                      else ...[
                        talk,
                        const SizedBox(height: 14),
                        nextCard,
                      ],
                      const SizedBox(height: 16),
                      if (wide)
                        GridView.count(
                          crossAxisCount: 3,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          children: tiles,
                        )
                      else
                        for (final tile in tiles)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: tile,
                          ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TalkCard extends StatelessWidget {
  const _TalkCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return LiquidGlassSurface(
      onTap: onTap,
      tint: AppColors.orange,
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: LayoutBuilder(
        builder: (_, c) {
          final compact = c.maxWidth < 500;
          final micSize = compact ? 72.0 : PatientTokens.talkButtonMin + 20;
          final mic = Container(
            width: micSize,
            height: micSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.gradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.orange.withValues(alpha: 0.3),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Icon(
              Icons.mic_rounded,
              color: Colors.white,
              size: compact ? 40 : 70,
            ),
          );
          final copy = Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: compact
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              // Narrow phones use a smaller title so the next reminder stays on the first screen.
              Text(
                t.talkToAunim,
                style: compact
                    ? context.text.titleLarge
                    : context.text.headlineLarge,
                textAlign: compact ? TextAlign.left : TextAlign.center,
              ),
              const SizedBox(height: 2),
              Text(
                t.tapAndSpeak,
                style: context.text.bodyLarge?.copyWith(color: context.inkSoft),
                textAlign: compact ? TextAlign.left : TextAlign.center,
              ),
            ],
          );
          return compact
              ? Row(
                  children: [
                    mic,
                    const SizedBox(width: 16),
                    Expanded(child: copy),
                  ],
                )
              : Column(children: [mic, const SizedBox(height: 16), copy]);
        },
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({required this.next, required this.onViewAll});
  final LocalOccurrence? next;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final n = next;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: AppColors.orange,
              ),
              const SizedBox(width: 8),
              Text(t.nextReminder, style: context.text.titleMedium),
            ],
          ),
          const SizedBox(height: 14),
          if (n == null)
            Text(t.nothingNext, style: context.text.bodyLarge)
          else
            Row(
              children: [
                IconBadge(occIcon(n), color: occColor(n), size: 64),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(n.title, style: context.text.titleLarge),
                      Text(
                        occLocalTime(n),
                        style: context.text.titleMedium?.copyWith(
                          color: AppColors.orangeDeep,
                        ),
                      ),
                      if (n.isMedication && n.data['dosage_text'] != null)
                        Text(
                          n.data['dosage_text'] as String,
                          style: context.text.bodyLarge,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: LiquidGlassButton(
              onPressed: onViewAll,
              icon: Icons.arrow_forward_rounded,
              label: t.viewAll,
              expand: true,
            ),
          ),
        ],
      ),
    );
  }
}

String formatHm(DateTime d) => hm(d);
