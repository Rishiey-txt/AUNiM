import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the AUNiM backend lives. Clients talk only to the AUNiM backend (INV-12) — never to model providers.
class AppConfig {
  static const _key = 'server_url';
  static String? _cached;

  static String defaultServer() {
    if (kIsWeb) {
      final base = Uri.base;
      // Served by the backend under /app/: the API is the same origin.
      if (base.path.startsWith('/app')) return base.origin;
      return '${base.scheme}://${base.host}:8000';
    }
    if (defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:8000'; // emulator -> host
    return 'http://localhost:8000';
  }

  static Future<String> server() async {
    if (_cached != null) return _cached!;
    final prefs = await SharedPreferences.getInstance();
    _cached = prefs.getString(_key) ?? defaultServer();
    return _cached!;
  }

  static String get serverSync => _cached ?? defaultServer();

  static Future<void> setServer(String url) async {
    var u = url.trim();
    if (u.endsWith('/')) u = u.substring(0, u.length - 1);
    if (!u.startsWith('http')) u = 'http://$u';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, u);
    _cached = u;
  }

  /// Absolute URL for a server-relative path such as a signed media link.
  static String resolve(String pathOrUrl) => pathOrUrl.startsWith('http') ? pathOrUrl : '$serverSync$pathOrUrl';

  static String platformName() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      default:
        return 'web';
    }
  }
}
