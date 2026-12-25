import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/platform/io.dart' as io;
import 'services/audio.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) AudioFiles.read = io.readFileBytes;
  runApp(ProviderScope(retry: (_, _) => null, child: const AunimApp()));
}
