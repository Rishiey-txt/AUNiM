import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/platform/io.dart' as io;
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import '../../services/audio.dart';
import '../../services/device_service.dart';
import 'common.dart';

/// Image from the offline cache when available (native), otherwise the signed server URL.
class CachedServerImage extends StatelessWidget {
  const CachedServerImage({
    super.key,
    required this.mediaId,
    required this.url,
    this.radius = 22,
    this.fit = BoxFit.cover,
  });
  final String? mediaId;
  final String? url;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (mediaId == null || !io.hasFileSystem) {
      return ServerImage(url, radius: radius, fit: fit);
    }
    return FutureBuilder<String?>(
      future: DeviceService.instance.cachedMedia(mediaId!),
      builder: (c, s) {
        final path = s.data;
        final provider = path == null ? null : io.fileImage(path);
        if (provider == null) return ServerImage(url, radius: radius, fit: fit);
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image(image: provider, fit: fit),
        );
      },
    );
  }
}

/// One memory per screen (reference 7): big photo, swipe or big arrows, Play voice, Talk about this (T3.4).
class MemoryViewPage extends StatefulWidget {
  const MemoryViewPage({
    super.key,
    required this.memoryId,
    this.autoplay = false,
  });
  final String memoryId;
  final bool autoplay;

  @override
  State<MemoryViewPage> createState() => _MemoryViewPageState();
}

class _MemoryViewPageState extends State<MemoryViewPage> {
  List<Json> _all = [];
  PageController? _pc;
  int _i = 0;
  bool _playing = false;
  bool _loadFailed = false;
  final Set<String> _viewed = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    AudioService.instance.stopOutput();
    _pc?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    List<Json> all;
    try {
      all = await DeviceService.instance.db.entities('memories');
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
      return;
    }
    if (!mounted) return;
    all.sort(
      (a, b) =>
          (b['pinned'] == true ? 1 : 0).compareTo(a['pinned'] == true ? 1 : 0),
    );
    final idx = all.indexWhere((m) => m['id'] == widget.memoryId);
    setState(() {
      _all = all;
      _i = idx < 0 ? 0 : idx;
      _pc = PageController(initialPage: _i);
    });
    _markViewed();
    if (widget.autoplay && all.isNotEmpty) _play();
  }

  void _markViewed() {
    if (_all.isEmpty) return;
    final id = _all[_i]['id'] as String;
    if (_viewed.add(id)) {
      DeviceService.instance.record('activity.memory_viewed', {
        'memory_id': id,
      });
    }
  }

  Json? _narration(Json m) => (m['media'] as List)
      .cast<Json>()
      .where((x) => x['role'] == 'narration' || x['kind'] == 'audio')
      .firstOrNull;

  Future<void> _play() async {
    final m = _all[_i];
    final locale = Localizations.localeOf(context).languageCode == 'en'
        ? 'en-IN'
        : 'ta-IN';
    final n = _narration(m);
    final description = m['photo_description'] as String?;
    if (n == null && (description == null || description.isEmpty)) return;
    if (_playing) {
      await AudioService.instance.stopOutput();
      setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    await DeviceService.instance.record('activity.memory_played', {
      'memory_id': m['id'],
      if (n != null) 'media_id': n['id'],
    });
    if (n == null) {
      await AudioService.instance.speakDevice(description!, locale);
    } else {
      final cached = await DeviceService.instance.cachedMedia(
        n['id'] as String,
      );
      if (cached != null) {
        await AudioService.instance.playFile(cached);
      } else {
        await AudioService.instance.playUrl(n['url'] as String);
      }
    }
    if (mounted) setState(() => _playing = false);
  }

  Widget _controls(BuildContext context) {
    final t = L10n.of(context);
    final previous = _NavButton(
      icon: Icons.chevron_left_rounded,
      label: t.previous,
      onTap: _i > 0
          ? () => _pc!.previousPage(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
            )
          : null,
    );
    final next = _NavButton(
      icon: Icons.chevron_right_rounded,
      label: t.next,
      onTap: _i < _all.length - 1
          ? () => _pc!.nextPage(
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOut,
            )
          : null,
    );
    final actions = [
      if (_narration(_all[_i]) != null || _all[_i]['photo_description'] != null)
        FilledButton.icon(
          onPressed: _play,
          icon: Icon(
            _playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
            size: 32,
          ),
          label: Text(_playing ? t.stop : t.playVoice),
        ),
      OutlinedButton.icon(
        onPressed: () => context.push('/p/talk-about/${_all[_i]['id']}'),
        icon: const Icon(Icons.record_voice_over_rounded, size: 28),
        label: Text(t.talkAboutThis),
      ),
    ];
    // Narrow phones: full-width actions above the arrows, so button labels are not broken mid-word.
    if (MediaQuery.sizeOf(context).width < 600) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final action in actions)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: action),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [previous, next],
          ),
        ],
      );
    }
    return Row(
      children: [
        previous,
        const SizedBox(width: 10),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: actions,
          ),
        ),
        const SizedBox(width: 10),
        next,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    if (_loadFailed) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: FilledButton(
            onPressed: () {
              setState(() => _loadFailed = false);
              _load();
            },
            child: Text(t.tryAgain),
          ),
        ),
      );
    }
    if (_pc == null) return const Scaffold(body: LoadingView());
    if (_all.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyView(icon: Icons.photo, title: t.noMemoriesYet),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(
                children: [
                  IconButton(
                    iconSize: 34,
                    constraints: const BoxConstraints(
                      minWidth: PatientTokens.touchMin,
                      minHeight: PatientTokens.touchMin,
                    ),
                    onPressed: () => context.canPop()
                        ? context.pop()
                        : context.go('/p/memories'),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const PatientSosShortcut(),
                  const Spacer(),
                  Text(
                    '${_i + 1} / ${_all.length}',
                    style: context.text.titleMedium,
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pc,
                itemCount: _all.length,
                onPageChanged: (i) {
                  AudioService.instance.stopOutput();
                  setState(() {
                    _i = i;
                    _playing = false;
                  });
                  _markViewed();
                },
                itemBuilder: (c, i) => _MemorySlide(memory: _all[i]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: MaxWidth(max: 900, child: _controls(context)),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: SizedBox(
      width: 72,
      height: 72,
      child: IconButton.filledTonal(
        onPressed: onTap,
        icon: Icon(icon, size: 44),
      ),
    ),
  );
}

class _MemorySlide extends StatelessWidget {
  const _MemorySlide({required this.memory});
  final Json memory;

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    final media = (memory['media'] as List).cast<Json>();
    final photo = media.where((x) => x['kind'] == 'photo').firstOrNull;
    final narration = media.where((x) => x['role'] == 'narration').firstOrNull;
    final people = (memory['people'] as List).cast<Json>();
    final narrator = narration == null
        ? null
        : people
              .where(
                (p) => p['id'] == narration['recorded_by_family_member_id'],
              )
              .firstOrNull;
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: MaxWidth(
        max: 900,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Capped so the title is visible without scrolling on short screens (the photo alone
            // used to fill the viewport there, pushing the title below the fold).
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.42,
              ),
              child: AspectRatio(
                aspectRatio: 4 / 3,
                child: photo == null
                    ? Container(
                        decoration: BoxDecoration(
                          color: AppColors.peach,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.auto_stories_rounded,
                            size: 120,
                            color: AppColors.orangeDeep,
                          ),
                        ),
                      )
                    : CachedServerImage(
                        mediaId: photo['id'] as String,
                        url: photo['url'] as String?,
                        radius: 26,
                        fit: BoxFit.contain,
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(memory['title'] as String, style: context.text.headlineLarge),
            if (memory['year_approx'] != null || memory['place'] != null)
              Text(
                [
                  if (memory['year_approx'] != null) '${memory['year_approx']}',
                  if (memory['place'] != null) memory['place'],
                ].join(' · '),
                style: context.text.titleMedium?.copyWith(
                  color: context.inkSoft,
                ),
              ),
            if (memory['story'] != null) ...[
              const SizedBox(height: 10),
              Text(memory['story'] as String, style: context.text.bodyLarge),
            ],
            if (narration != null) ...[
              const SizedBox(height: 14),
              AppCard(
                child: Row(
                  children: [
                    const IconBadge(Icons.graphic_eq_rounded, size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            narrator != null
                                ? t.voiceMemoryFrom(narrator['name'] as String)
                                : t.voiceMemories,
                            style: context.text.titleMedium,
                          ),
                          Text(
                            t.recordedOn(
                              DateFormat('d MMM yyyy').format(
                                DateTime.parse(
                                  narration['created_at'] as String,
                                ).toLocal(),
                              ),
                            ),
                            style: context.text.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
