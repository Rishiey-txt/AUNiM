import 'dart:convert';

import 'package:drift/drift.dart';

import 'platform/db_open.dart';

/// Persistent on-device store (drift/SQLite; WASM on web). It survives app kills and reboots, so reminders and cached
/// memories keep working offline (B3.5, T2.5). Tables are created with plain SQL — no code generation needed.
class LocalDb extends GeneratedDatabase {
  LocalDb(super.executor);

  static LocalDb open() => LocalDb(openDeviceDb('aunim_device'));

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  static const _schema = [
    'CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL)',
    // One row per occurrence in the device window; local_state tracks what happened on this device.
    'CREATE TABLE IF NOT EXISTS occurrences (id TEXT PRIMARY KEY, data TEXT NOT NULL, due_utc INTEGER NOT NULL, '
        'server_status TEXT NOT NULL, local_state TEXT NOT NULL DEFAULT \'pending\', fired_at INTEGER, '
        'resolved_at INTEGER, snoozes INTEGER NOT NULL DEFAULT 0, next_fire_utc INTEGER)',
    'CREATE INDEX IF NOT EXISTS occ_due ON occurrences(due_utc)',
    'CREATE TABLE IF NOT EXISTS entities (entity TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, '
        'PRIMARY KEY(entity, id))',
    // Append-only device events awaiting upload; lane 0 = SOS (priority), 1 = everything else.
    'CREATE TABLE IF NOT EXISTS outbox (event_id TEXT PRIMARY KEY, lane INTEGER NOT NULL, data TEXT NOT NULL, '
        'created_at INTEGER NOT NULL, sent_at INTEGER)',
    'CREATE TABLE IF NOT EXISTS sos (event_id TEXT PRIMARY KEY, created_at INTEGER NOT NULL, status TEXT NOT NULL, '
        'data TEXT NOT NULL)',
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(onCreate: (m) async {
        for (final s in _schema) {
          await customStatement(s);
        }
      }, beforeOpen: (_) async {
        for (final s in _schema) {
          await customStatement(s);
        }
      });

  // --- kv ---
  Future<String?> getKv(String k) async {
    final r = await customSelect('SELECT v FROM kv WHERE k = ?', variables: [Variable(k)]).getSingleOrNull();
    return r?.read<String>('v');
  }

  Future<void> setKv(String k, String? v) async {
    if (v == null) {
      await customStatement('DELETE FROM kv WHERE k = ?', [k]);
    } else {
      await customStatement('INSERT INTO kv(k, v) VALUES(?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v', [k, v]);
    }
  }

  // --- entities (patient, family, memories, medications, routines, events) ---
  Future<void> putEntity(String entity, String id, Map<String, dynamic> data) => customStatement(
      'INSERT INTO entities(entity, id, data) VALUES(?, ?, ?) ON CONFLICT(entity, id) DO UPDATE SET data = excluded.data',
      [entity, id, jsonEncode(data)]);

  Future<void> replaceEntities(String entity, List<Map<String, dynamic>> rows) => transaction(() async {
        await customStatement('DELETE FROM entities WHERE entity = ?', [entity]);
        for (final r in rows) {
          await putEntity(entity, r['id'] as String, r);
        }
      });

  Future<void> deleteEntity(String entity, String id) =>
      customStatement('DELETE FROM entities WHERE entity = ? AND id = ?', [entity, id]);

  Future<List<Map<String, dynamic>>> entities(String entity) async {
    final rows = await customSelect('SELECT data FROM entities WHERE entity = ?', variables: [Variable(entity)]).get();
    return rows.map((r) => jsonDecode(r.read<String>('data')) as Map<String, dynamic>).toList();
  }

  Future<Map<String, dynamic>?> entity(String entity, String id) async {
    final r = await customSelect('SELECT data FROM entities WHERE entity = ? AND id = ?',
        variables: [Variable(entity), Variable(id)]).getSingleOrNull();
    return r == null ? null : jsonDecode(r.read<String>('data')) as Map<String, dynamic>;
  }

  // --- occurrences ---
  Future<List<LocalOccurrence>> occurrences({int? fromUtcMs, int? toUtcMs}) async {
    final rows = await customSelect(
      'SELECT * FROM occurrences WHERE due_utc >= ? AND due_utc <= ? ORDER BY due_utc',
      variables: [Variable(fromUtcMs ?? 0), Variable(toUtcMs ?? 1 << 52)],
    ).get();
    return rows.map(LocalOccurrence.fromRow).toList();
  }

  Future<LocalOccurrence?> occurrence(String id) async {
    final r = await customSelect('SELECT * FROM occurrences WHERE id = ?', variables: [Variable(id)]).getSingleOrNull();
    return r == null ? null : LocalOccurrence.fromRow(r);
  }

  Future<void> upsertOccurrence(Map<String, dynamic> data) {
    final due = DateTime.parse(data['scheduled_for_utc'] as String).millisecondsSinceEpoch;
    return customStatement(
      'INSERT INTO occurrences(id, data, due_utc, server_status) VALUES(?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET data = excluded.data, due_utc = excluded.due_utc, server_status = excluded.server_status',
      [data['id'], jsonEncode(data), due, data['status']],
    );
  }

  Future<void> updateOccurrenceLocal(String id,
          {String? localState, int? firedAt, int? resolvedAt, int? snoozes, int? nextFireUtc, bool clearNextFire = false}) =>
      customStatement(
        'UPDATE occurrences SET local_state = COALESCE(?, local_state), fired_at = COALESCE(?, fired_at), '
        'resolved_at = COALESCE(?, resolved_at), snoozes = COALESCE(?, snoozes), '
        'next_fire_utc = CASE WHEN ? THEN NULL ELSE COALESCE(?, next_fire_utc) END WHERE id = ?',
        [localState, firedAt, resolvedAt, snoozes, clearNextFire ? 1 : 0, nextFireUtc, id],
      );

  Future<void> pruneOccurrences(int beforeUtcMs) =>
      customStatement('DELETE FROM occurrences WHERE due_utc < ?', [beforeUtcMs]);

  // --- outbox ---
  Future<void> enqueue(String eventId, int lane, Map<String, dynamic> data, int nowMs) => customStatement(
      'INSERT OR IGNORE INTO outbox(event_id, lane, data, created_at) VALUES(?, ?, ?, ?)',
      [eventId, lane, jsonEncode(data), nowMs]);

  Future<List<Map<String, dynamic>>> pending(int lane, {int limit = 200}) async {
    final rows = await customSelect(
      'SELECT data FROM outbox WHERE sent_at IS NULL AND lane = ? ORDER BY created_at LIMIT ?',
      variables: [Variable(lane), Variable(limit)],
    ).get();
    return rows.map((r) => jsonDecode(r.read<String>('data')) as Map<String, dynamic>).toList();
  }

  Future<void> markSent(List<String> ids, int nowMs) async {
    for (final id in ids) {
      await customStatement('UPDATE outbox SET sent_at = ? WHERE event_id = ?', [nowMs, id]);
    }
  }

  Future<int> pendingCount() async {
    final r = await customSelect('SELECT COUNT(*) AS c FROM outbox WHERE sent_at IS NULL').getSingle();
    return r.read<int>('c');
  }

  // --- sos ---
  Future<void> putSos(String eventId, int createdAt, String status, Map<String, dynamic> data) => customStatement(
      'INSERT INTO sos(event_id, created_at, status, data) VALUES(?, ?, ?, ?) '
      'ON CONFLICT(event_id) DO UPDATE SET status = excluded.status, data = excluded.data',
      [eventId, createdAt, status, jsonEncode(data)]);

  Future<Map<String, dynamic>?> latestSos() async {
    final r = await customSelect('SELECT * FROM sos ORDER BY created_at DESC LIMIT 1').getSingleOrNull();
    if (r == null) return null;
    return {
      'event_id': r.read<String>('event_id'),
      'created_at': r.read<int>('created_at'),
      'status': r.read<String>('status'),
      ...jsonDecode(r.read<String>('data')) as Map<String, dynamic>,
    };
  }

  /// Revocation wipe (D2.5, T7.2): remove every trace of the patient from this device.
  Future<void> wipe() async {
    for (final t in ['kv', 'occurrences', 'entities', 'outbox', 'sos']) {
      await customStatement('DELETE FROM $t');
    }
  }
}

class LocalOccurrence {
  LocalOccurrence({
    required this.id,
    required this.data,
    required this.dueUtc,
    required this.serverStatus,
    required this.localState,
    this.firedAt,
    this.resolvedAt,
    this.snoozes = 0,
    this.nextFireUtc,
  });

  factory LocalOccurrence.fromRow(QueryRow r) => LocalOccurrence(
        id: r.read<String>('id'),
        data: jsonDecode(r.read<String>('data')) as Map<String, dynamic>,
        dueUtc: DateTime.fromMillisecondsSinceEpoch(r.read<int>('due_utc'), isUtc: true),
        serverStatus: r.read<String>('server_status'),
        localState: r.read<String>('local_state'),
        firedAt: r.readNullable<int>('fired_at'),
        resolvedAt: r.readNullable<int>('resolved_at'),
        snoozes: r.read<int>('snoozes'),
        nextFireUtc: r.readNullable<int>('next_fire_utc'),
      );

  final String id;
  final Map<String, dynamic> data;
  final DateTime dueUtc;
  final String serverStatus;

  /// pending | triggered | snoozed | acknowledged | reported_taken | reported_not_taken | completed | missed
  final String localState;
  final int? firedAt;
  final int? resolvedAt;
  final int snoozes;
  final int? nextFireUtc;

  String get kind => data['kind'] as String;
  String get title => (data['title'] ?? '') as String;
  bool get isMedication => kind == 'medication';
  int get graceMin => (data['grace_window_min'] ?? 60) as int;
  int get followupMin => (data['followup_window_min'] ?? 30) as int;
  int get maxSnoozes => (data['max_snoozes'] ?? 2) as int;
  int get snoozeMin => (data['snooze_min'] ?? 10) as int;
  List<int> get leadTimes => ((data['lead_times_min'] ?? [0]) as List).map((e) => (e as num).toInt()).toList();
  bool get cancelled => serverStatus == 'cancelled';
  bool get resolved =>
      const {'acknowledged', 'reported_taken', 'reported_not_taken', 'completed', 'missed'}.contains(localState) ||
      const {'acknowledged', 'reported_taken', 'reported_not_taken', 'completed', 'missed', 'cancelled'}
          .contains(serverStatus);

  /// The status to show on the patient's Today list (device evidence first, server second).
  String get displayStatus {
    if (cancelled) return 'cancelled';
    if (localState != 'pending') return localState;
    return serverStatus;
  }
}
