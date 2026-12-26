import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../config.dart';
import '../theme.dart';

Future<void> showServerSheet(BuildContext context) async {
  final ctrl = TextEditingController(text: AppConfig.serverSync);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(c).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L10n.of(c).serverSheetTitle, style: c.text.titleLarge),
          const SizedBox(height: 6),
          Text(
            L10n.of(c).serverSheetBody,
            style: c.text.bodySmall,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: ctrl,
            decoration: InputDecoration(labelText: L10n.of(c).serverSheetLabel),
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              TextButton(
                onPressed: () => ctrl.text = AppConfig.defaultServer(),
                child: Text(L10n.of(c).serverSheetReset),
              ),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  await AppConfig.setServer(ctrl.text);
                  if (c.mounted) Navigator.pop(c);
                },
                child: Text(L10n.of(c).serverSheetSave),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
