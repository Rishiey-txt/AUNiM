import 'package:aunim/core/config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Android default and saved emulator address use the live server',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({
        'server_url': 'https://10.0.2.2:8000',
      });

      expect(AppConfig.defaultServer(), AppConfig.liveServer);
      expect(await AppConfig.server(), AppConfig.liveServer);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('server_url'), AppConfig.liveServer);
    },
  );
}
