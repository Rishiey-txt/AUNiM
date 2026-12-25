import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'config.dart';

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message, [this.details]);
  final int status;
  final String code;
  final String message;
  final Object? details;

  bool get isOffline => status == 0;
  bool get isAuth => status == 401;

  @override
  String toString() => message;
}

/// Credentials live in the platform keystore (secure storage). Two independent identities can exist on one install:
/// a caregiver account and a paired patient device.
class Secrets {
  static const _s = FlutterSecureStorage();
  static Future<String?> read(String k) => _s.read(key: k);
  static Future<void> write(String k, String? v) => v == null ? _s.delete(key: k) : _s.write(key: k, value: v);
  static Future<void> clear(List<String> keys) async {
    for (final k in keys) {
      await _s.delete(key: k);
    }
  }
}

typedef Json = Map<String, dynamic>;

/// Thin HTTP client for the AUNiM backend. [AuthMode.caregiver] refreshes tokens transparently.
class Api {
  Api._();
  static final Api instance = Api._();

  final _client = http.Client();
  String? _access;
  String? _refresh;
  String? _deviceToken;
  Future<bool>? _refreshing;
  void Function()? onCaregiverSignedOut;
  void Function()? onDeviceRevoked;

  Future<void> load() async {
    _access = await Secrets.read('cg_access');
    _refresh = await Secrets.read('cg_refresh');
    _deviceToken = await Secrets.read('device_token');
  }

  bool get hasCaregiver => _refresh != null;
  bool get hasDevice => _deviceToken != null;

  Future<void> setCaregiverTokens(String? access, String? refresh) async {
    _access = access;
    _refresh = refresh;
    await Secrets.write('cg_access', access);
    await Secrets.write('cg_refresh', refresh);
  }

  Future<void> setDeviceToken(String? token) async {
    _deviceToken = token;
    await Secrets.write('device_token', token);
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = Uri.parse(AppConfig.serverSync);
    final p = Uri.parse(path);
    return base.replace(path: p.path, queryParameters: {...p.queryParameters, ...?query}.isEmpty ? null : {...p.queryParameters, ...?query});
  }

  Map<String, String> _headers(bool device, {bool json = true}) => {
        if (json) 'Content-Type': 'application/json',
        if (device && _deviceToken != null) 'Authorization': 'Bearer $_deviceToken',
        if (!device && _access != null) 'Authorization': 'Bearer $_access',
      };

  Future<dynamic> get(String path, {Map<String, String>? query, bool device = false}) =>
      _send('GET', path, query: query, device: device);
  Future<dynamic> post(String path, [Object? body, bool device = false]) => _send('POST', path, body: body, device: device);
  Future<dynamic> patch(String path, Object? body) => _send('PATCH', path, body: body);
  Future<dynamic> put(String path, Object? body) => _send('PUT', path, body: body);
  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(String method, String path,
      {Object? body, Map<String, String>? query, bool device = false, bool retried = false}) async {
    await AppConfig.server();
    final req = http.Request(method, _uri(path, query))..headers.addAll(_headers(device));
    if (body != null) req.body = jsonEncode(body);
    http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 90)));
    } on TimeoutException {
      throw ApiError(0, 'timeout', 'The server took too long to respond.');
    } catch (_) {
      throw ApiError(0, 'offline', 'Cannot reach the AUNiM server.');
    }
    return _handle(res, () async {
      if (!device && !retried && await _refreshTokens()) {
        return _send(method, path, body: body, query: query, device: device, retried: true);
      }
      return null;
    }, device);
  }

  Future<dynamic> _handle(http.Response res, Future<dynamic> Function() retry, bool device) async {
    if (res.statusCode == 204) return null;
    dynamic data;
    try {
      data = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      data = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    final err = (data is Map && data['error'] is Map) ? data['error'] as Map : const {};
    final code = (err['code'] ?? 'http_${res.statusCode}').toString();
    final message = (err['message'] ?? 'Request failed (${res.statusCode})').toString();
    if (res.statusCode == 401) {
      if (device) {
        if (code == 'device_revoked' || code == 'invalid_device') onDeviceRevoked?.call();
      } else if (code == 'token_expired' || code == 'invalid_token') {
        final again = await retry();
        if (again != null) return again;
        await setCaregiverTokens(null, null);
        onCaregiverSignedOut?.call();
      }
    }
    throw ApiError(res.statusCode, code, message, err['details']);
  }

  Future<bool> _refreshTokens() {
    if (_refresh == null) return Future.value(false);
    return _refreshing ??= () async {
      try {
        final res = await _client.post(_uri('/v1/auth/refresh'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode({'refresh_token': _refresh}));
        if (res.statusCode != 200) return false;
        final data = jsonDecode(res.body) as Json;
        await setCaregiverTokens(data['access_token'] as String, data['refresh_token'] as String);
        return true;
      } catch (_) {
        return false;
      } finally {
        Future.microtask(() => _refreshing = null);
      }
    }();
  }

  /// Signed upload: request a link, then PUT the raw bytes (T3.2).
  Future<Json> uploadMedia(String patientId, String kind, String mime, List<int> bytes,
      {String? filename, String? recordedBy, String? consentRef}) async {
    final link = await post('/v1/patients/$patientId/media/upload-url', {
      'kind': kind,
      'mime': mime,
      'bytes': bytes.length,
      'filename': filename,
      'recorded_by_family_member_id': recordedBy,
      'consent_ref': consentRef,
    }) as Json;
    final res = await _client
        .put(_uri(link['upload_path'] as String), headers: {'Content-Type': mime}, body: bytes)
        .timeout(const Duration(minutes: 5));
    return await _handle(res, () async => null, false) as Json;
  }

  /// Multipart audio turn for server-side STT (IndicConformer).
  Future<Json> audioTurn(String sessionId, List<int> bytes, String mime,
      {String language = 'ta', String? occurrenceId, String? stage}) async {
    await AppConfig.server();
    final req = http.MultipartRequest('POST', _uri('/v1/conversation/turns/audio'))
      ..headers.addAll(_headers(true, json: false))
      ..fields['session_id'] = sessionId
      ..fields['language'] = language
      ..files.add(http.MultipartFile.fromBytes('audio', bytes, filename: 'speech', contentType: MediaType.parse(mime.split(';').first)));
    if (occurrenceId != null) req.fields['active_occurrence_id'] = occurrenceId;
    if (stage != null) req.fields['reminder_stage'] = stage;
    http.Response res;
    try {
      res = await http.Response.fromStream(await _client.send(req).timeout(const Duration(seconds: 120)));
    } catch (_) {
      throw ApiError(0, 'offline', 'Cannot reach the AUNiM server.');
    }
    return await _handle(res, () async => null, true) as Json;
  }

  Future<List<int>> fetchBytes(String url) async {
    final res = await _client.get(Uri.parse(AppConfig.resolve(url)));
    if (res.statusCode != 200) throw ApiError(res.statusCode, 'download_failed', 'Download failed');
    return res.bodyBytes;
  }
}
