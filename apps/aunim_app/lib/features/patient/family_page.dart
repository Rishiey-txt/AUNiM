import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../l10n/app_localizations.dart';
import 'common.dart';
import 'memory_view_page.dart';
import 'shell.dart';

/// Family (reference 8): verified family members with photos; Call buttons for quick-call contacts.
class PatientFamilyPage extends StatelessWidget {
  const PatientFamilyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = L10n.of(context);
    return DeviceData<List<Json>>(
      load: (db) => db.entities('family'),
      builder: (context, family) {
        family.sort(
          (a, b) => (b['is_quick_call'] == true ? 1 : 0).compareTo(
            a['is_quick_call'] == true ? 1 : 0,
          ),
        );
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PatientHeader(title: t.family, back: true),
            if (family.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: EmptyView(icon: Icons.diversity_3, title: t.noFamilyYet),
              ),
            for (final f in family)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: AppCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 84,
                            height: 84,
                            child: (f['photo'] as Map?)?['thumb_url'] != null
                                ? CachedServerImage(
                                    mediaId:
                                        (f['photo'] as Map)['id'] as String,
                                    url:
                                        (f['photo'] as Map)['thumb_url']
                                            as String,
                                    radius: 42,
                                  )
                                : PersonAvatar(
                                    name: f['name'] as String,
                                    size: 84,
                                  ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f['name'] as String,
                                  style: context.text.headlineSmall,
                                ),
                                Text(
                                  f['relationship'] as String,
                                  style: context.text.titleMedium?.copyWith(
                                    color: context.inkSoft,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (f['phone'] != null && f['is_quick_call'] == true) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.center,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(
                                120,
                                PatientTokens.touchMin,
                              ),
                            ),
                            onPressed: () async {
                              if (!await confirm(
                                context,
                                t.call,
                                f['name'] as String,
                                ok: t.call,
                                cancel: t.cancel,
                              )) {
                                return;
                              }
                              final opened = await launchUrl(
                                Uri(
                                  scheme: 'tel',
                                  path: (f['phone'] as String).replaceAll(
                                    ' ',
                                    '',
                                  ),
                                ),
                              );
                              if (!opened && context.mounted) {
                                toast(context, t.callUnavailable, error: true);
                              }
                            },
                            icon: const Icon(Icons.call_rounded, size: 28),
                            label: Text(t.call),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
