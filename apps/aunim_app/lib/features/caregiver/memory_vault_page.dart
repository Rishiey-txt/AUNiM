import '../../core/conversation_languages.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

const categories = [
  'family',
  'marriage',
  'childhood',
  'school',
  'festivals',
  'travel',
  'work',
  'friends',
  'home',
  'other',
];

String mimeFor(String? ext, String kind) {
  final e = (ext ?? '').toLowerCase();
  return switch (e) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'jpg' || 'jpeg' => 'image/jpeg',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'wav' => 'audio/wav',
    'ogg' => 'audio/ogg',
    'webm' => kind == 'video' ? 'video/webm' : 'audio/webm',
    'mov' => 'video/quicktime',
    'mp4' => kind == 'audio' ? 'audio/mp4' : 'video/mp4',
    _ =>
      kind == 'photo'
          ? 'image/jpeg'
          : (kind == 'audio' ? 'audio/mpeg' : 'video/mp4'),
  };
}

class MemoryVaultPage extends ConsumerWidget {
  const MemoryVaultPage({super.key, required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final write = canWrite(patient);
    final drafts = ref.watch(apiGet(pp(patient, '/ai-drafts')));
    final draftCount = (drafts.value as List?)?.length ?? 0;
    return DefaultTabController(
      length: 2,
      child: CgPage(
        title: 'Memory vault',
        subtitle: 'Only verified memories are used by the companion',
        scroll: false,
        showHeader: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  const Tab(text: 'Memories'),
                  Tab(
                    text: draftCount > 0
                        ? 'AI drafts ($draftCount)'
                        : 'AI drafts',
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _Memories(patient: patient),
                  _Drafts(patient: patient),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Memories extends ConsumerWidget {
  const _Memories({required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/memories?include_archived=true');
    final write = canWrite(patient);
    return SingleChildScrollView(
      child: Column(
        children: [
          ref
              .watch(apiGet(path))
              .when(
                loading: () => const LoadingView(),
                error: (e, _) =>
                    ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
                data: (d) {
                  final list = (d as List).cast<Json>();
                  if (list.isEmpty) {
                    return EmptyView(
                      icon: Icons.photo_library_outlined,
                      title: 'No memories yet',
                      body: 'Add a photo, the people in it, roughly when it was, and the story. You can attach a family member\'s voice too.',
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: CardGrid(
                      max: 3,
                      minWidth: 280,
                      children: [
                        for (final m in list)
                          _MemoryCard(
                            memory: m,
                            patient: patient,
                            write: write,
                          ),
                      ],
                    ),
                  );
                },
              ),
          if (write)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: FilledButton.icon(
                onPressed: () => memoryWizard(context, ref, patient),
                icon: const Icon(Icons.add),
                label: const Text('Add memory'),
              ),
            ),
        ],
      ),
    );
  }
}

class _MemoryCard extends ConsumerWidget {
  const _MemoryCard({
    required this.memory,
    required this.patient,
    required this.write,
  });
  final Json memory;
  final Json patient;
  final bool write;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = (memory['media'] as List).cast<Json>();
    final photo = media.where((x) => x['kind'] == 'photo').firstOrNull;
    final hasNarration = media.any((x) => x['role'] == 'narration');
    void refresh() =>
        ref.invalidate(apiGet(pp(patient, '/memories?include_archived=true')));
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 10,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ServerImage(
                  photo?['thumb_url'] as String? ??
                      (media
                              .where((x) => x['poster_url'] != null)
                              .firstOrNull?['poster_url']
                          as String?),
                  radius: 0,
                ),
                if (memory['archived'] == true)
                  Container(
                    color: Colors.black45,
                    alignment: Alignment.center,
                    child: const Text(
                      'Archived',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: VerificationBadge(
                    verification: memory['verification'] as String,
                    source: memory['source'] as String?,
                  ),
                ),
                if (memory['pinned'] == true)
                  const Positioned(
                    top: 8,
                    right: 8,
                    child: Icon(Icons.push_pin, color: Colors.white),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  memory['title'] as String,
                  style: context.text.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [
                    memory['category'],
                    if (memory['year_approx'] != null)
                      '${memory['year_approx']}',
                    if (memory['place'] != null) memory['place'],
                  ].join(' · '),
                  style: context.text.bodySmall,
                ),
                if ((memory['people'] as List).isNotEmpty)
                  Text(
                    (memory['people'] as List).map((x) => x['name']).join(', '),
                    style: context.text.labelSmall,
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (hasNarration)
                      const StatusChip(
                        'Voice',
                        color: AppColors.blue,
                        icon: Icons.graphic_eq,
                      ),
                    if (memory['photo_description'] != null) ...[
                      const SizedBox(width: 6),
                      StatusChip(
                        memory['photo_description_source'] == 'ai_approved'
                            ? 'AI description approved'
                            : 'Description',
                        color: AppColors.purple,
                      ),
                    ],
                    const Spacer(),
                    if (write)
                      PopupMenuButton<String>(
                        onSelected: (v) async {
                          switch (v) {
                            case final target
                                when target.startsWith('translate-'):
                              final language = target.substring(
                                'translate-'.length,
                              );
                              final translated = await guard(
                                context,
                                () => Api.instance.post(
                                  pp(
                                    patient,
                                    '/memories/${memory['id']}/translate',
                                  ),
                                  {'target_language': '$language-IN'},
                                ),
                                success: 'Translation draft ready for review',
                              );
                              if (translated != null)
                                ref.invalidate(
                                  apiGet(pp(patient, '/ai-drafts')),
                                );
                            case 'edit':
                              await memoryWizard(
                                context,
                                ref,
                                patient,
                                existing: memory,
                              );
                            case 'suggest':
                              final d = await guard(
                                context,
                                () => Api.instance.post(
                                  pp(
                                    patient,
                                    '/memories/${memory['id']}/suggest-description',
                                  ),
                                ),
                                success:
                                    'Draft created — review it in AI drafts',
                              );
                              if (d != null)
                                ref.invalidate(
                                  apiGet(pp(patient, '/ai-drafts')),
                                );
                            case 'pin':
                              await guard(
                                context,
                                () => Api.instance.patch(
                                  pp(patient, '/memories/${memory['id']}'),
                                  {'pinned': !(memory['pinned'] == true)},
                                ),
                              );
                            case 'archive':
                              await guard(
                                context,
                                () => Api.instance.post(
                                  pp(
                                    patient,
                                    '/memories/${memory['id']}/archive',
                                  ),
                                ),
                              );
                            case 'approve':
                              await guard(
                                context,
                                () => Api.instance.post(
                                  pp(
                                    patient,
                                    '/memories/${memory['id']}/approve',
                                  ),
                                ),
                              );
                            case 'delete':
                              if (await confirm(
                                    context,
                                    'Delete memory?',
                                    'This removes it from every device. Media files stay in the library.',
                                    danger: true,
                                  ) &&
                                  context.mounted) {
                                await guard(
                                  context,
                                  () => Api.instance.delete(
                                    pp(patient, '/memories/${memory['id']}'),
                                  ),
                                );
                              }
                          }
                          refresh();
                        },
                        itemBuilder: (_) => [
                          for (final entry in conversationLanguages.entries)
                            if (entry.key != 'ta-Latn')
                              PopupMenuItem(
                                value: 'translate-${entry.key}',
                                child: Text('Draft ${entry.value} translation'),
                              ),
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit'),
                          ),
                          if (photo != null)
                            const PopupMenuItem(
                              value: 'suggest',
                              child: Text(
                                'Suggest photo description (AI draft)',
                              ),
                            ),
                          PopupMenuItem(
                            value: 'pin',
                            child: Text(
                              memory['pinned'] == true
                                  ? 'Unpin'
                                  : 'Pin (keep offline on device)',
                            ),
                          ),
                          if (memory['verification'] != 'verified')
                            const PopupMenuItem(
                              value: 'approve',
                              child: Text('Approve'),
                            ),
                          PopupMenuItem(
                            value: 'archive',
                            child: Text(
                              memory['archived'] == true
                                  ? 'Unarchive'
                                  : 'Archive',
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete'),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaGrid extends ConsumerWidget {
  const _MediaGrid({required this.patient, required this.kind});
  final Json patient;
  final String kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, kind == 'photo' ? '/media?kind=photo' : '/media');
    return ref
        .watch(apiGet(path))
        .when(
          loading: () => const LoadingView(),
          error: (e, _) =>
              ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
          data: (d) {
            final list = (d as List)
                .cast<Json>()
                .where(
                  (m) => kind == 'photo'
                      ? m['kind'] == 'photo'
                      : m['kind'] != 'photo',
                )
                .toList();
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (canWrite(patient))
                  AppCard(
                    color: context.tint,
                    onTap: () async {
                      await uploadPicked(
                        context,
                        patient,
                        kind == 'photo' ? 'photo' : 'audio',
                      );
                      ref.invalidate(apiGet(path));
                    },
                    child: Column(
                      children: [
                        const Icon(
                          Icons.cloud_upload_outlined,
                          size: 34,
                          color: AppColors.orange,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          kind == 'photo'
                              ? 'Upload photos'
                              : 'Upload a voice recording or video',
                          style: context.text.titleSmall,
                        ),
                        Text(
                          'Location data in photos is removed automatically.',
                          style: context.text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                if (list.isEmpty)
                  const EmptyView(
                    icon: Icons.perm_media_outlined,
                    title: 'Nothing uploaded yet',
                  ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final m in list)
                      SizedBox(
                        width: 150,
                        height: 150,
                        child: m['kind'] == 'photo' || m['poster_url'] != null
                            ? ServerImage(
                                (m['thumb_url'] ?? m['poster_url']) as String?,
                              )
                            : AppCard(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.graphic_eq_rounded,
                                      color: AppColors.blue,
                                      size: 36,
                                    ),
                                    Text(
                                      '${((m['duration_ms'] ?? 0) as int) ~/ 1000}s',
                                      style: context.text.labelMedium,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                  ],
                ),
              ],
            );
          },
        );
  }
}

/// Pick and upload files. Voice recordings of family members need a consent reference (T3.2, T7.5).
Future<List<Json>> uploadPicked(
  BuildContext context,
  Json patient,
  String kind, {
  String? recordedBy,
  String? consentRef,
}) async {
  final files = await FilePicker.pickFiles(
    type: kind == 'photo'
        ? FileType.image
        : (kind == 'audio' ? FileType.audio : FileType.video),
  );
  final out = <Json>[];
  for (final f in files) {
    if (!context.mounted) break;
    final k = kind;
    final m = await guard(
      context,
      () async => Api.instance.uploadMedia(
        patient['id'] as String,
        k,
        mimeFor(f.extension, k),
        await f.readAsBytes(),
        filename: f.name,
        recordedBy: recordedBy,
        consentRef: consentRef,
      ),
    );
    if (m != null) out.add(m);
  }
  if (out.isNotEmpty && context.mounted)
    toast(context, 'Uploaded ${out.length} file${out.length == 1 ? '' : 's'}');
  return out;
}

class _Drafts extends ConsumerWidget {
  const _Drafts({required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/ai-drafts');
    return ref
        .watch(apiGet(path))
        .when(
          loading: () => const LoadingView(),
          error: (e, _) =>
              ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
          data: (d) {
            final list = (d as List).cast<Json>();
            if (list.isEmpty) {
              return const EmptyView(
                icon: Icons.auto_awesome_outlined,
                title: 'No drafts to review',
                body: 'Create a translation or photo description draft from a memory’s menu.',
              );
            }
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final dr in list) _DraftCard(draft: dr, patient: patient),
              ],
            );
          },
        );
  }
}

class _DraftCard extends ConsumerStatefulWidget {
  const _DraftCard({required this.draft, required this.patient});
  final Json draft;
  final Json patient;

  @override
  ConsumerState<_DraftCard> createState() => _DraftCardState();
}

class _DraftCardState extends ConsumerState<_DraftCard> {
  late final _c = TextEditingController(
    text: (widget.draft['content'] as Map)['text'] as String? ?? '',
  );

  Future<void> _decide(bool approve) async {
    final p = widget.patient;
    await guard(
      context,
      () => Api.instance.post(
        pp(
          p,
          '/ai-drafts/${widget.draft['id']}/${approve ? 'approve' : 'reject'}',
        ),
        approve ? {'edited_text': _c.text.trim()} : null,
      ),
      success: approve
          ? 'Approved — the companion may now use this draft'
          : 'Draft rejected',
    );
    ref.invalidate(apiGet(pp(p, '/ai-drafts')));
    ref.invalidate(apiGet(pp(p, '/memories?include_archived=true')));
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.draft['model_info'] as Map? ?? {};
    final translation = widget.draft['kind'] == 'translation';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const StatusChip(
                  'AI draft — needs review',
                  color: AppColors.purple,
                  icon: Icons.auto_awesome,
                ),
                Text(
                  '${info['model'] ?? ''} · ${info['prompt_version'] ?? ''}',
                  style: context.text.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (translation) ...[
              const Text('Original story'),
              Text(
                (widget.draft['content'] as Map)['original'] as String? ?? '',
              ),
              const SizedBox(height: 10),
              const Text(
                'Check names, dates and relationships before approving.',
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _c,
              maxLines: 5,
              minLines: 2,
              decoration: InputDecoration(
                labelText: translation
                    ? 'Translation (editable)'
                    : 'Photo description (editable)',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (canWrite(widget.patient)) ...[
                  TextButton(
                    onPressed: () => _decide(false),
                    child: const Text('Reject'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => _decide(true),
                    child: const Text('Approve'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> memoryWizard(
  BuildContext context,
  WidgetRef ref,
  Json patient, {
  Json? existing,
}) async {
  final family = ((await ref.read(
    apiGet(pp(patient, '/family-members')).future,
  )) as List).cast<Json>();
  if (!context.mounted) return;
  final title = TextEditingController(
    text: existing?['title'] as String? ?? '',
  );
  final story = TextEditingController(
    text: existing?['story'] as String? ?? '',
  );
  final place = TextEditingController(
    text: existing?['place'] as String? ?? '',
  );
  final year = TextEditingController(
    text: existing?['year_approx']?.toString() ?? '',
  );
  final desc = TextEditingController(
    text: existing?['photo_description'] as String? ?? '',
  );
  final tagCtrl = TextEditingController();
  var category = (existing?['category'] as String?) ?? 'family';
  final people = <String>{
    ...((existing?['people'] as List?) ?? []).map((x) => x['id'] as String),
  };
  final tags = <String>[...((existing?['tags'] as List?) ?? []).cast<String>()];
  final media = <Json>[...((existing?['media'] as List?) ?? []).cast<Json>()];
  var pinned = existing?['pinned'] == true;
  String? narratorId;
  var consentGiven = false;

  final ok = await openWizard(
    context,
    Wizard(
      title: existing == null ? 'Add a memory' : 'Edit memory',
      steps: [
        WizardStep(
          title: 'Photo & media',
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final m in media)
                    Stack(
                      children: [
                        SizedBox(
                          width: 110,
                          height: 110,
                          child: m['kind'] == 'audio'
                              ? AppCard(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.graphic_eq,
                                        color: AppColors.blue,
                                      ),
                                      Text(
                                        m['role'] == 'narration'
                                            ? 'Narration'
                                            : 'Audio',
                                        style: c.text.labelSmall,
                                      ),
                                    ],
                                  ),
                                )
                              : ServerImage(
                                  (m['thumb_url'] ?? m['poster_url'])
                                      as String?,
                                ),
                        ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: IconButton.filledTonal(
                            iconSize: 16,
                            icon: const Icon(Icons.close),
                            onPressed: () => set(() => media.remove(m)),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Add photos'),
                    onPressed: () async {
                      final up = await uploadPicked(c, patient, 'photo');
                      set(() {
                        for (final m in up) {
                          media.add({
                            ...m,
                            'role': media.any((x) => x['role'] == 'primary')
                                ? 'supporting'
                                : 'primary',
                          });
                        }
                      });
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Add video'),
                    onPressed: () async {
                      final up = await uploadPicked(c, patient, 'video');
                      set(
                        () => media.addAll(
                          up.map((m) => {...m, 'role': 'supporting'}),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const Divider(height: 28),
              Text(
                'Family voice narration (optional)',
                style: c.text.titleSmall,
              ),
              Text(
                'A recording of a family member telling this story. Needs their permission.',
                style: c.text.bodySmall,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: narratorId,
                decoration: const InputDecoration(
                  labelText: 'Who is speaking?',
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Choose…')),
                  for (final f in family)
                    DropdownMenuItem(
                      value: f['id'] as String,
                      child: Text('${f['name']} (${f['relationship']})'),
                    ),
                ],
                onChanged: (v) => set(() => narratorId = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: consentGiven,
                onChanged: (v) => set(() => consentGiven = v ?? false),
                title: const Text(
                  'They agreed to their voice being stored and played to the patient',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.mic_none),
                  label: const Text('Upload narration'),
                  onPressed: narratorId == null || !consentGiven
                      ? null
                      : () async {
                          final up = await uploadPicked(
                            c,
                            patient,
                            'audio',
                            recordedBy: narratorId,
                            consentRef:
                                'caregiver-attested:${DateTime.now().toUtc().toIso8601String()}',
                          );
                          set(
                            () => media.addAll(
                              up.map((m) => {...m, 'role': 'narration'}),
                            ),
                          );
                        },
                ),
              ),
            ],
          ),
        ),
        WizardStep(
          title: 'People',
          build: (c, set) => family.isEmpty
              ? Text(
                  'Add family members first (Family page) to link them to memories.',
                  style: c.text.bodyMedium,
                )
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in family)
                      FilterChip(
                        avatar: PersonAvatar(
                          name: f['name'] as String,
                          size: 24,
                        ),
                        label: Text('${f['name']} · ${f['relationship']}'),
                        selected: people.contains(f['id']),
                        onSelected: (v) => set(
                          () => v
                              ? people.add(f['id'] as String)
                              : people.remove(f['id']),
                        ),
                      ),
                  ],
                ),
        ),
        WizardStep(
          title: 'When & where',
          validate: () =>
              year.text.isNotEmpty && int.tryParse(year.text) == null
              ? 'Year must be a number'
              : null,
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final cat in categories)
                    ChoiceChip(
                      label: Text(cat[0].toUpperCase() + cat.substring(1)),
                      selected: category == cat,
                      onSelected: (_) => set(() => category = cat),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: year,
                decoration: const InputDecoration(
                  labelText: 'Approximate year (optional)',
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: place,
                decoration: const InputDecoration(
                  labelText: 'Place (optional)',
                ),
              ),
            ],
          ),
        ),
        WizardStep(
          title: 'Story',
          validate: () =>
              title.text.trim().isEmpty ? 'Give the memory a title' : null,
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(
                  labelText: 'Title, e.g. "Meena\'s wedding"',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: story,
                maxLines: 6,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: 'The story — AUNiM will only ever say what is written here',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: desc,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: 'What is in the photo? (optional)',
                ),
              ),
            ],
          ),
        ),
        WizardStep(
          title: 'Tags',
          build: (c, set) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Words the patient might use — in English, Tamil or Thanglish (e.g. wedding, kalyanam, கல்யாணம்).',
                style: c.text.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in tags)
                    InputChip(
                      label: Text(t),
                      onDeleted: () => set(() => tags.remove(t)),
                    ),
                ],
              ),
              TextField(
                controller: tagCtrl,
                decoration: const InputDecoration(
                  labelText: 'Add tag and press enter',
                ),
                onSubmitted: (v) => set(() {
                  if (v.trim().isNotEmpty && !tags.contains(v.trim()))
                    tags.add(v.trim());
                  tagCtrl.clear();
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: pinned,
                onChanged: (v) => set(() => pinned = v),
                title: const Text(
                  'Pin — always keep this memory available offline',
                ),
              ),
            ],
          ),
        ),
      ],
      review: (c) => Column(
        children: [
          ReviewRow('Title', title.text.trim()),
          ReviewRow(
            'People',
            family
                .where((f) => people.contains(f['id']))
                .map((f) => f['name'])
                .join(', '),
          ),
          ReviewRow(
            'When / where',
            [
              category,
              year.text,
              place.text,
            ].where((s) => s.isNotEmpty).join(' · '),
          ),
          ReviewRow('Story', story.text.trim()),
          ReviewRow(
            'Media',
            '${media.where((m) => m['kind'] == 'photo').length} photo(s), ${media.where((m) => m['role'] == 'narration').length} narration(s)',
          ),
          ReviewRow('Tags', tags.join(', ')),
          const SizedBox(height: 8),
          const Align(
            alignment: Alignment.centerLeft,
            child: VerificationBadge(verification: 'verified'),
          ),
        ],
      ),
      onSubmit: () async {
        final body = {
          'title': title.text.trim(),
          'story': story.text.trim().isEmpty ? null : story.text.trim(),
          'category': category,
          'year_approx': int.tryParse(year.text),
          'place': place.text.trim().isEmpty ? null : place.text.trim(),
          'photo_description': desc.text.trim().isEmpty
              ? null
              : desc.text.trim(),
          'pinned': pinned,
          'people_ids': people.toList(),
          'tags': tags,
          'media': [
            for (final m in media)
              {'media_id': m['id'], 'role': m['role'] ?? 'supporting'},
          ],
        };
        final r = await guard(
          context,
          () => existing == null
              ? Api.instance.post(pp(patient, '/memories'), body)
              : Api.instance.patch(
                  pp(patient, '/memories/${existing['id']}'),
                  body,
                ),
        );
        return r != null;
      },
    ),
  );
  if (ok)
    ref.invalidate(apiGet(pp(patient, '/memories?include_archived=true')));
}
