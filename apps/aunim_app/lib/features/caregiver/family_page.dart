import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/profile_validation.dart';
import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import 'memory_vault_page.dart';
import 'providers.dart';
import 'shell.dart';
import 'widgets.dart';

class FamilyPage extends ConsumerWidget {
  const FamilyPage({super.key, required this.patient});
  final Json patient;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = pp(patient, '/family-members');
    final write = canWrite(patient);
    return CgPage(
      title: 'Family',
      subtitle: 'The companion only names people recorded here',
      showHeader: false,
      actions: [
        if (write)
          FilledButton.icon(
            onPressed: () => _edit(context, ref),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Add person'),
          ),
      ],
      child: ref
          .watch(apiGet(path))
          .when(
            loading: () => const LoadingView(),
            error: (e, _) =>
                ErrorView(e, onRetry: () => ref.invalidate(apiGet(path))),
            data: (d) {
              final list = (d as List).cast<Json>();
              if (list.isEmpty) {
                return EmptyView(
                  icon: Icons.diversity_3_outlined,
                  title: 'No family members yet',
                  body: 'Add children, grandchildren, siblings and close friends, with the names the patient uses for them.',
                );
              }
              return CardGrid(
                max: 3,
                minWidth: 300,
                children: [
                  for (final f in list)
                    AppCard(
                      onTap: write
                          ? () => _edit(context, ref, existing: f)
                          : null,
                      child: Row(
                        children: [
                          PersonAvatar(
                            name: f['name'] as String,
                            photoUrl:
                                (f['photo'] as Map?)?['thumb_url'] as String?,
                            size: 54,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f['name'] as String,
                                  style: context.text.titleSmall,
                                ),
                                Text(
                                  f['relationship'] as String,
                                  style: context.text.bodySmall,
                                ),
                                if ((f['aliases'] as List).isNotEmpty)
                                  Text(
                                    'Also: ${(f['aliases'] as List).join(', ')}',
                                    style: context.text.labelSmall,
                                  ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    const VerificationBadge(
                                      verification: 'verified',
                                    ),
                                    if (f['is_quick_call'] == true)
                                      const StatusChip(
                                        'Quick call',
                                        color: AppColors.green,
                                        icon: Icons.call,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    Json? existing,
  }) async {
    final name = TextEditingController(
      text: existing?['name'] as String? ?? '',
    );
    final rel = TextEditingController(
      text: existing?['relationship'] as String? ?? '',
    );
    final aliases = TextEditingController(
      text: ((existing?['aliases'] as List?) ?? []).join(', '),
    );
    final phone = TextEditingController(
      text: existing?['phone'] as String? ?? '',
    );
    final pron = TextEditingController(
      text: existing?['pronunciation_hint'] as String? ?? '',
    );
    final notes = TextEditingController(
      text: existing?['notes'] as String? ?? '',
    );
    String? phoneError;
    var quick = existing?['is_quick_call'] == true;
    String? photoId = (existing?['photo'] as Map?)?['id'] as String?;
    String? photoUrl = (existing?['photo'] as Map?)?['thumb_url'] as String?;
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(
            existing == null ? 'Add family member' : 'Edit ${existing['name']}',
          ),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      PersonAvatar(
                        name: name.text.isEmpty ? '?' : name.text,
                        photoUrl: photoUrl,
                        size: 60,
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton(
                        onPressed: () async {
                          final up = await uploadPicked(c, patient, 'photo');
                          if (up.isNotEmpty) {
                            set(() {
                              photoId = up.first['id'] as String;
                              photoUrl = up.first['thumb_url'] as String?;
                            });
                          }
                        },
                        child: const Text('Photo'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: rel,
                    decoration: const InputDecoration(
                      labelText: 'Relationship (daughter, son, grandson…)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: aliases,
                    decoration: const InputDecoration(
                      labelText: 'Other names, comma separated',
                      helperText:
                          'Nicknames and Tamil spelling, e.g. Meenu, மீனா',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: pron,
                    decoration: const InputDecoration(
                      labelText: 'Pronunciation hint (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phone,
                    decoration: InputDecoration(
                      labelText: 'Phone (for the Call button)',
                      errorText: phoneError,
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notes,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: quick,
                    onChanged: (v) => set(() => quick = v),
                    title: const Text(
                      'Show on the patient\'s Family screen with a Call button',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () async {
                  if (await confirm(
                        c,
                        'Remove ${existing['name']}?',
                        'They will no longer be mentioned by the companion.',
                        danger: true,
                      ) &&
                      c.mounted) {
                    await guard(
                      c,
                      () => Api.instance.post(
                        pp(
                          patient,
                          '/family-members/${existing['id']}/archive',
                        ),
                      ),
                    );
                    if (c.mounted) Navigator.pop(c, true);
                  }
                },
                child: const Text(
                  'Remove',
                  style: TextStyle(color: AppColors.red),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (name.text.trim().isEmpty || rel.text.trim().isEmpty)
                  return toast(
                    c,
                    'Name and relationship are required',
                    error: true,
                  );
                set(() => phoneError = validateOptionalPhone(phone.text));
                if (phoneError != null) return;
                final body = {
                  'name': name.text.trim(),
                  'relationship': rel.text.trim(),
                  'aliases': aliases.text
                      .split(',')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList(),
                  'pronunciation_hint': pron.text.trim().isEmpty
                      ? null
                      : pron.text.trim(),
                  'phone': phone.text.trim().isEmpty ? null : phone.text.trim(),
                  'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
                  'is_quick_call': quick,
                  'photo_media_id': photoId,
                };
                final r = await guard(
                  c,
                  () => existing == null
                      ? Api.instance.post(pp(patient, '/family-members'), body)
                      : Api.instance.patch(
                          pp(patient, '/family-members/${existing['id']}'),
                          body,
                        ),
                );
                if (r != null && c.mounted) Navigator.pop(c, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) ref.invalidate(apiGet(pp(patient, '/family-members')));
  }
}
