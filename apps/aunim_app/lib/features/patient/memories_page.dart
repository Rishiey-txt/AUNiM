import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import 'common.dart';
import 'memory_view_page.dart';
import 'shell.dart';

/// Memories gallery (reference 6): caregiver-selected photos, videos and voice memories.
class MemoriesPage extends StatefulWidget {
  const MemoriesPage({super.key});

  @override
  State<MemoriesPage> createState() => _MemoriesPageState();
}

class _MemoriesPageState extends State<MemoriesPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return DeviceData<List<Json>>(
      load: (db) => db.entities('memories'),
      builder: (context, all) {
        all.sort(
          (a, b) => (b['pinned'] == true ? 1 : 0).compareTo(
            a['pinned'] == true ? 1 : 0,
          ),
        );
        bool has(Json m, String kind, [String? role]) =>
            (m['media'] as List).any(
              (x) => x['kind'] == kind && (role == null || x['role'] == role),
            );
        final lists = [
          all
              .where((m) => has(m, 'photo') || !(m['media'] as List).isNotEmpty)
              .toList(),
          all.where((m) => has(m, 'video')).toList(),
          all.where((m) => has(m, 'audio')).toList(),
        ];
        final list = lists[_tab];
        final cols = (context.width / 300).floor().clamp(2, 5);
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PatientHeader(title: t.navMemories),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (i, label) in [
                    (0, t.photos),
                    (1, t.videos),
                    (2, t.voiceMemories),
                  ])
                    ChoiceChip(
                      label: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(label, style: context.text.titleMedium),
                      ),
                      selected: _tab == i,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyView(
                  icon: Icons.photo_library_outlined,
                  title: t.noMemoriesYet,
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GridView.count(
                crossAxisCount: cols,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                children: [
                  for (final m in list)
                    _MemoryCard(memory: m, isVoice: _tab == 2),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({required this.memory, required this.isVoice});

  final Json memory;
  final bool isVoice;

  @override
  Widget build(BuildContext context) {
    final createdAtRaw = memory['created_at'];
    final createdAt = createdAtRaw is String
        ? DateTime.tryParse(createdAtRaw)?.toLocal()
        : null;
    final recordedOn = createdAt == null
        ? null
        : DateFormat(
            'd MMM yyyy',
            Localizations.localeOf(context).languageCode,
          ).format(createdAt);
    final noPreview = _memoryPreviewUrl(memory) == null;
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () =>
          context.push('/p/memory/${memory['id']}${isVoice ? '?play=1' : ''}'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Thumb(memory: memory),
          if (noPreview)
            Positioned(
              top: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.orangeDeep,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  L10n.of(context).memoryPlaceholder,
                  style: context.text.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 22, 12, 10),
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(22),
                ),
                gradient: LinearGradient(
                  colors: [Colors.transparent, Colors.black54],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    memory['title'] as String,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (recordedOn != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.calendar_today_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            recordedOn,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.text.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (isVoice)
            const Center(
              child: Icon(
                Icons.play_circle_fill_rounded,
                size: 64,
                color: Colors.white,
              ),
            ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.memory});
  final Json memory;

  @override
  Widget build(BuildContext context) {
    final media = (memory['media'] as List).cast<Json>();
    final photo = media.where((x) => x['kind'] == 'photo').firstOrNull;
    final url = _memoryPreviewUrl(memory);
    if (url == null) {
      return Container(
        decoration: BoxDecoration(
          color: AppColors.peach,
          borderRadius: BorderRadius.circular(22),
        ),
        child: const Center(
          child: Icon(
            Icons.auto_stories_rounded,
            size: 56,
            color: AppColors.orangeDeep,
          ),
        ),
      );
    }
    return CachedServerImage(
      mediaId: (photo ?? {})['id'] as String?,
      url: url,
      radius: 22,
    );
  }
}

String? _memoryPreviewUrl(Json memory) {
  final media = (memory['media'] as List).cast<Json>();
  final photo = media.where((x) => x['kind'] == 'photo').firstOrNull;
  return (photo?['thumb_url'] ??
          media
              .where((x) => x['poster_url'] != null)
              .firstOrNull?['poster_url'])
      as String?;
}
