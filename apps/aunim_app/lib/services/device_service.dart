import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/api.dart';
import '../core/config.dart';
import '../core/local_db.dart';
import '../core/platform/io.dart' as io;
import '../core/util.dart';
import 'audio.dart';
import 'notifications.dart';

/// Everything a paired patient device does in the background: sync (D2.5), the on-device reminder engine
/// (D2.3/D3.3, INV-07, INV-08), SOS with honest dispatch state (INV-09) and the offline media cache (T3.5).
class DeviceService extends ChangeNotifier {
  DeviceService._();
  static final instance = DeviceService._();

  static const clock = Clock();
  late final LocalDb db = LocalDb.open();

  bool running = false;
  bool online = true;
  DateTime? lastSync;
  int clockOffsetMs = 0;
  bool clockKnown = false;
  String? reminderTitleMedicine; // localised OS notification title, set by the UI
  String Function(String title)? reminderTitleRoutine;
  String Function(int minutes, String title)? reminderSoonText;

  Timer? _syncTimer;
  Timer? _tick;
  StreamSubscription<dynamic>? _conn;
  bool _syncing = false;
  final _due = StreamController<String>.broadcast();
  String? showingReminder;

  /// Occurrence ids that need the full-screen reminder now.
  Stream<String> get dueReminders => _due.stream;

  // ------------------------------------------------------------------------------------------------ lifecycle

  Future<void> start() async {
    if (running) return;
    running = true;
    final off = await db.getKv('clock_offset_ms');
    if (off != null) {
      clockOffsetMs = int.parse(off);
      clockKnown = true;
    }
    await recover();
    unawaited(sync());
    _syncTimer = Timer.periodic(const Duration(seconds: 45), (_) => sync());
    _tick = Timer.periodic(const Duration(seconds: 10), (_) => _checkDue());
    _conn = Connectivity().onConnectivityChanged.listen((_) => sync());
  }

  void stop() {
    running = false;
    _syncTimer?.cancel();
    _tick?.cancel();
    _conn?.cancel();
  }

  DateTime utcEstimate() => clock.nowUtc().add(Duration(milliseconds: clockOffsetMs));
  String get clockConfidence => clockKnown && clockOffsetMs.abs() < 120000 ? 'high' : 'low';

  // ------------------------------------------------------------------------------------------------ events

  Future<void> record(String type, Map<String, dynamic> payload, {DateTime? at}) async {
    final id = newId();
    final device = at ?? clock.nowUtc();
    await db.enqueue(
      id,
      1,
      {
        'event_id': id,
        'type': type,
        'occurred_at_device': device.toIso8601String(),
        'occurred_at_utc_estimate': device.add(Duration(milliseconds: clockOffsetMs)).toIso8601String(),
        'clock_confidence': clockConfidence,
        'payload': payload,
      },
      clock.nowUtc().millisecondsSinceEpoch,
    );
    unawaited(_push());
  }

  Future<void> _pushSos() async {
    for (final ev in await db.pending(0)) {
      try {
        final view = await Api.instance.post('/v1/sync/sos', ev, true) as Json;
        await db.markSent([ev['event_id'] as String], clock.nowUtc().millisecondsSinceEpoch);
        await _storeSos(ev['event_id'] as String, view);
      } on ApiError catch (e) {
        if (e.isOffline) {
          online = false;
          notifyListeners();
          return;
        }
      }
    }
  }

  Future<void> _push() async {
    await _pushSos(); // priority lane first (T6.3)
    final batch = await db.pending(1);
    if (batch.isEmpty) return;
    try {
      final res = await Api.instance.post(
          '/v1/sync/events', {'device_clock_utc': clock.nowUtc().toIso8601String(), 'events': batch}, true) as Json;
      final done = <String>[];
      for (final r in (res['results'] as List).cast<Json>()) {
        // accepted, duplicate and rejected are all final answers from the server; never resend them.
        done.add(r['event_id'] as String);
      }
      await db.markSent(done, clock.nowUtc().millisecondsSinceEpoch);
      for (final o in (res['occurrences'] as List? ?? []).cast<Json>()) {
        await db.upsertOccurrence(o);
      }
      online = true;
    } on ApiError catch (e) {
      if (e.isOffline) online = false;
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------------------------------------ sync

  Future<void> sync() async {
    if (_syncing || !Api.instance.hasDevice) return;
    _syncing = true;
    try {
      await _push();
      final cursor = await db.getKv('cursor');
      final before = clock.nowUtc();
      final data = await Api.instance.get('/v1/sync/pull', query: cursor == null ? null : {'cursor': cursor}, device: true)
          as Json;
      final after = clock.nowUtc();
      final server = parseUtc(data['server_time_utc'] as String);
      final mid = before.add(after.difference(before) ~/ 2);
      clockOffsetMs = server.difference(mid).inMilliseconds;
      clockKnown = true;
      await db.setKv('clock_offset_ms', '$clockOffsetMs');
      await _apply(data);
      await db.setKv('cursor', '${data['cursor']}');
      lastSync = clock.now();
      online = true;
      await scheduleOs();
      await _checkDue();
      unawaited(_reportHealth());
      unawaited(_cacheMedia());
    } on ApiError catch (e) {
      if (e.isOffline) online = false;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  Future<void> _apply(Json data) async {
    if (data['patient'] != null) await db.putEntity('patient', 'self', data['patient'] as Json);
    for (final e in ['family', 'memories', 'medications', 'routines', 'events']) {
      if (data[e] != null) await db.replaceEntities(e, (data[e] as List).cast<Json>());
    }
    for (final t in (data['tombstones'] as List? ?? []).cast<Json>()) {
      const map = {'family_member': 'family', 'memory': 'memories', 'medication': 'medications', 'routine': 'routines',
                   'calendar_event': 'events'};
      final e = map[t['entity']];
      if (e != null) await db.deleteEntity(e, t['id'] as String);
    }
    for (final o in ((data['occurrences'] as Map)['items'] as List).cast<Json>()) {
      await db.upsertOccurrence(o);
    }
    await db.pruneOccurrences(clock.nowUtc().subtract(const Duration(days: 2)).millisecondsSinceEpoch);
  }

  // ------------------------------------------------------------------------------------------------ reminders

  int _notifId(String occId, String suffix) => stableId('$occId:$suffix');

  String _titleFor(LocalOccurrence o) {
    if (o.isMedication) return reminderTitleMedicine ?? 'Time for your medicine';
    return reminderTitleRoutine?.call(o.title) ?? o.title;
  }

  String _bodyFor(LocalOccurrence o) {
    if (o.isMedication) {
      // Verbatim caregiver-entered text (INV-02).
      return [o.title, o.data['dosage_text'], o.data['instructions_text']].whereType<String>().where((s) => s.isNotEmpty).join(' — ');
    }
    return (o.data['detail'] ?? o.data['location'] ?? '') as String;
  }

  /// Register the persisted window with the OS: nearest first, at most 60 (iOS keeps 64 pending per app).
  Future<void> scheduleOs() async {
    final n = OsNotifications.instance;
    final now = clock.nowUtc();
    final occs = await db.occurrences(fromUtcMs: now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch);
    final want = <int, ({DateTime at, String title, String body, String payload, bool full})>{};
    for (final o in occs) {
      if (o.cancelled || o.resolved) continue;
      if (o.localState == 'snoozed' && o.nextFireUtc != null) {
        final at = DateTime.fromMillisecondsSinceEpoch(o.nextFireUtc!, isUtc: true);
        if (at.isAfter(now)) {
          want[_notifId(o.id, 'snooze${o.snoozes}')] = (at: at, title: _titleFor(o), body: _bodyFor(o), payload: o.id, full: true);
        }
        continue;
      }
      if (o.localState != 'pending') continue;
      for (final lead in o.leadTimes) {
        final at = o.dueUtc.subtract(Duration(minutes: lead));
        if (!at.isAfter(now)) continue;
        if (lead == 0) {
          want[_notifId(o.id, 'due')] = (at: at, title: _titleFor(o), body: _bodyFor(o), payload: o.id, full: true);
        } else {
          final soon = reminderSoonText?.call(lead, o.title) ?? 'In $lead minutes: ${o.title}';
          want[_notifId(o.id, 'lead$lead')] = (at: at, title: soon, body: _bodyFor(o), payload: 'lead:${o.id}', full: false);
        }
      }
    }
    final ordered = want.entries.toList()..sort((a, b) => a.value.at.compareTo(b.value.at));
    final keep = Map.fromEntries(ordered.take(60));
    final existing = await n.pendingIds();
    for (final id in existing.difference(keep.keys.toSet())) {
      await n.cancel(id);
    }
    for (final e in keep.entries) {
      if (existing.contains(e.key)) continue;
      await n.schedule(id: e.key, utc: e.value.at, title: e.value.title, body: e.value.body, payload: e.value.payload,
          fullScreen: e.value.full);
    }
    await db.setKv('os_pending', '${keep.length}');
  }

  /// Boot/launch recovery (D3.3, INV-08): due-but-unfired occurrences inside the grace window fire once
  /// (`fired_late`, or `fired` if the OS already posted it); older ones are recorded `missed` silently.
  Future<void> recover() async {
    final now = clock.nowUtc();
    final active = await OsNotifications.instance.activeIds();
    for (final o in await db.occurrences(
        fromUtcMs: now.subtract(const Duration(days: 1)).millisecondsSinceEpoch, toUtcMs: now.millisecondsSinceEpoch)) {
      if (o.cancelled || o.resolved || o.localState != 'pending') continue;
      final age = now.difference(o.dueUtc);
      if (age.inMinutes <= o.graceMin) {
        final osFired = active.contains(_notifId(o.id, 'due'));
        await _fire(o, late: !osFired, at: osFired ? o.dueUtc : now);
      } else {
        await db.updateOccurrenceLocal(o.id, localState: 'missed', resolvedAt: now.millisecondsSinceEpoch);
        await record('reminder.missed', {'occurrence_id': o.id}, at: now);
      }
    }
    notifyListeners();
  }

  Future<void> _fire(LocalOccurrence o, {bool late = false, DateTime? at}) async {
    final now = clock.nowUtc();
    await db.updateOccurrenceLocal(o.id, localState: 'triggered', firedAt: now.millisecondsSinceEpoch, clearNextFire: true);
    await record(late ? 'reminder.fired_late' : 'reminder.fired', {'occurrence_id': o.id}, at: at ?? now);
    await db.setKv('last_fire_utc', now.toIso8601String());
    _due.add(o.id);
  }

  Future<void> _checkDue() async {
    final now = clock.nowUtc();
    for (final o in await db.occurrences(
        fromUtcMs: now.subtract(const Duration(days: 1)).millisecondsSinceEpoch, toUtcMs: now.millisecondsSinceEpoch)) {
      if (o.cancelled || o.resolved) continue;
      if (o.localState == 'pending') {
        if (now.difference(o.dueUtc).inMinutes <= o.graceMin) {
          await _fire(o);
        } else {
          await db.updateOccurrenceLocal(o.id, localState: 'missed', resolvedAt: now.millisecondsSinceEpoch);
          await record('reminder.missed', {'occurrence_id': o.id});
        }
      } else if (o.localState == 'snoozed' && o.nextFireUtc != null && now.millisecondsSinceEpoch >= o.nextFireUtc!) {
        await _fire(o);
      } else if (o.localState == 'triggered' && o.firedAt != null &&
          now.millisecondsSinceEpoch - o.firedAt! > o.followupMin * 60000) {
        // It played and nobody answered within the follow-up window: device evidence `missed` (D3.3).
        await db.updateOccurrenceLocal(o.id, localState: 'missed', resolvedAt: now.millisecondsSinceEpoch);
        await record('reminder.missed', {'occurrence_id': o.id});
        notifyListeners();
      }
    }
  }

  Future<void> acknowledge(String id) async {
    await OsNotifications.instance.cancel(_notifId(id, 'due'));
    await db.updateOccurrenceLocal(id, localState: 'acknowledged', resolvedAt: clock.nowUtc().millisecondsSinceEpoch);
    await record('reminder.acknowledged', {'occurrence_id': id});
    notifyListeners();
  }

  /// INV-03: only an explicit yes/no answer becomes a report; "not sure" leaves the occurrence `acknowledged`.
  Future<void> report(String id, bool taken) async {
    await db.updateOccurrenceLocal(id, localState: taken ? 'reported_taken' : 'reported_not_taken');
    await record(taken ? 'reminder.report_taken' : 'reminder.report_not_taken', {'occurrence_id': id, 'answer': taken});
    notifyListeners();
  }

  Future<void> complete(String id) async {
    await db.updateOccurrenceLocal(id, localState: 'completed', resolvedAt: clock.nowUtc().millisecondsSinceEpoch);
    await record('reminder.completed', {'occurrence_id': id});
    notifyListeners();
  }

  /// Returns false if the snooze limit is reached.
  Future<bool> snooze(String id) async {
    final o = await db.occurrence(id);
    if (o == null || o.snoozes >= o.maxSnoozes) return false;
    final at = clock.nowUtc().add(Duration(minutes: o.snoozeMin));
    await db.updateOccurrenceLocal(id, localState: 'snoozed', snoozes: o.snoozes + 1, nextFireUtc: at.millisecondsSinceEpoch);
    await record('reminder.snoozed', {'occurrence_id': id});
    await scheduleOs();
    notifyListeners();
    return true;
  }

  // ------------------------------------------------------------------------------------------------ SOS

  /// Creates the SOS locally first (works offline), sounds the local alarm, then uploads on the priority lane.
  Future<String> raiseSos({String trigger = 'button'}) async {
    final id = newId();
    final now = clock.nowUtc();
    final ev = {
      'event_id': id,
      'occurred_at_utc_estimate': utcEstimate().toIso8601String(),
      'clock_confidence': clockConfidence,
      'trigger': trigger,
    };
    await db.putSos(id, now.millisecondsSinceEpoch, 'local_only', {});
    await db.enqueue(id, 0, ev, now.millisecondsSinceEpoch);
    unawaited(AudioService.instance.sosAlarm());
    unawaited(_pushSos().then((_) => notifyListeners()));
    return id;
  }

  Future<void> _storeSos(String eventId, Json view) async {
    final row = await db.latestSos();
    await db.putSos(eventId, (row?['event_id'] == eventId ? row!['created_at'] as int : clock.nowUtc().millisecondsSinceEpoch),
        view['status'] as String, view);
  }

  /// Latest known dispatch state for the SOS screen. Never claims more than the server has confirmed.
  Future<Json> sosStatus(String eventId) async {
    await _pushSos();
    try {
      final view = await Api.instance.get('/v1/device/sos/$eventId', device: true) as Json;
      await _storeSos(eventId, view);
      online = true;
      return view;
    } on ApiError catch (e) {
      if (e.isOffline) online = false;
      final row = await db.latestSos();
      return {'status': row?['event_id'] == eventId ? row!['status'] : 'local_only', 'offline': true, ...?row};
    }
  }

  // ------------------------------------------------------------------------------------------------ health

  Future<Json> health() async {
    final h = <String, Object?>{...await OsNotifications.instance.health()};
    h['platform'] = AppConfig.platformName();
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        h['battery_optimisation_exempt'] = await Permission.ignoreBatteryOptimizations.isGranted;
      } catch (_) {}
    }
    try {
      h['microphone_permission'] = await AudioService.instance.micPermission();
    } catch (_) {}
    h['last_successful_fire_utc'] = await db.getKv('last_fire_utc');
    try {
      h['app_version'] = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    return h;
  }

  Future<void> _reportHealth() async {
    final last = await db.getKv('health_reported');
    final h = await health();
    final enc = jsonEncode(h..remove('last_successful_fire_utc'));
    if (last == enc) return;
    await db.setKv('health_reported', enc);
    await record('device.health', {...h, 'last_successful_fire_utc': await db.getKv('last_fire_utc')});
  }

  // ------------------------------------------------------------------------------------------------ media cache

  /// Pinned memories plus the most recent ones are kept on the device within a budget (T3.5).
  Future<void> _cacheMedia() async {
    if (!io.hasFileSystem) return;
    final mems = await db.entities('memories');
    mems.sort((a, b) => (b['pinned'] == true ? 1 : 0).compareTo(a['pinned'] == true ? 1 : 0));
    var budget = 300 * 1024 * 1024;
    for (final m in mems.take(40)) {
      for (final med in (m['media'] as List).cast<Json>()) {
        if (med['kind'] == 'video') continue;
        final key = 'media:${med['id']}';
        final existing = await db.getKv(key);
        if (existing != null && await io.fileExists(existing)) continue;
        try {
          final bytes = await Api.instance.fetchBytes(med['url'] as String);
          budget -= bytes.length;
          if (budget < 0) return;
          final path = await io.writeCacheFile('${med['id']}${med['kind'] == 'audio' ? '.m4a' : '.jpg'}', bytes);
          if (path != null) await db.setKv(key, path);
        } catch (_) {
          return;
        }
      }
    }
  }

  Future<String?> cachedMedia(String mediaId) async {
    final p = await db.getKv('media:$mediaId');
    if (p != null && await io.fileExists(p)) return p;
    return null;
  }

  // ------------------------------------------------------------------------------------------------ wipe

  /// Revocation wipe: local DB, cached media and OS notifications.
  Future<void> wipe() async {
    stop();
    for (final id in await OsNotifications.instance.pendingIds()) {
      await OsNotifications.instance.cancel(id);
    }
    await db.wipe();
    await io.deleteCacheDir();
    clockKnown = false;
    clockOffsetMs = 0;
  }
}
