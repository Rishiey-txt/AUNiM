import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api.dart';
import '../core/util.dart';
import 'audio.dart';
import 'notifications.dart';

/// In-app notification channel for caregivers. Fetching an alert and putting it on screen is what the backend counts
/// as `delivered` (INV-09), so receipts are only posted after the alert has been surfaced locally.
class CaregiverInbox extends ChangeNotifier {
  CaregiverInbox._();
  static final instance = CaregiverInbox._();

  Timer? _timer;
  final Set<String> _seen = {};
  List<Json> items = [];
  List<Json> activeSos = [];
  bool _first = true;
  final _incoming = StreamController<Json>.broadcast();

  Stream<Json> get incoming => _incoming.stream;
  int get unread => items.where((n) => n['read_at'] == null).length;

  void start() {
    _timer?.cancel();
    _first = true;
    unawaited(poll());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => poll());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    items = [];
    activeSos = [];
    _seen.clear();
  }

  Future<void> poll() async {
    try {
      final list = (await Api.instance.get('/v1/notifications/inbox') as List).cast<Json>();
      final fresh = list.where((n) => n['delivered_at'] == null && !_seen.contains(n['id'])).toList();
      items = list;
      for (final n in fresh) {
        _seen.add(n['id'] as String);
        _incoming.add(n);
        if (n['kind'] == 'sos') unawaited(AudioService.instance.sosAlarm(loop: false));
        await OsNotifications.instance.show(stableId(n['id'] as String), n['title'] as String, n['body'] as String,
            payload: 'inbox:${n['id']}', caregiver: true);
      }
      if (fresh.isNotEmpty) {
        await Api.instance.post('/v1/notifications/receipts', {'ids': fresh.map((n) => n['id']).toList()});
      }
      if (_first) {
        _seen.addAll(list.map((n) => n['id'] as String));
        _first = false;
      }
      activeSos = (await Api.instance.get('/v1/sos/active') as List).cast<Json>();
      notifyListeners();
    } on ApiError {
      // Offline or signed out: keep last state; the next poll retries.
    }
  }

  Future<void> markRead(List<String> ids) async {
    if (ids.isEmpty) return;
    try {
      await Api.instance.post('/v1/notifications/read', {'ids': ids});
      await poll();
    } on ApiError {
      // ignore
    }
  }
}
