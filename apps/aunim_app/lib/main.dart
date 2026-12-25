import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/platform/io.dart' as io;
import 'services/audio.dart';
import 'services/notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.server();
  if (!kIsWeb) AudioFiles.read = io.readFileBytes;
  await OsNotifications.instance.init();
  await AudioService.instance.init();
  runApp(ProviderScope(retry: (_, _) => null, child: const AunimApp()));
}
