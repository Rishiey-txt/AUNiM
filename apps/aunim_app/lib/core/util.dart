import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

/// Injectable clock (A7): domain code reads time through [Clock.now], never DateTime.now() directly.
class Clock {
  const Clock();
  DateTime now() => DateTime.now();
  DateTime nowUtc() => DateTime.now().toUtc();
}

const _uuid = Uuid();

/// UUIDv7 (sortable); device events carry these for idempotency.
String newId() => _uuid.v7();

/// Redacting logger (INV-13): only allow-listed keys are ever printed.
class Log {
  static const _allowed = {'event', 'status', 'kind', 'count', 'code', 'occurrence_id', 'stage', 'platform', 'result'};

  static void info(String event, [Map<String, Object?> fields = const {}]) {
    if (!kDebugMode) return;
    final clean = {'event': event, for (final e in fields.entries) if (_allowed.contains(e.key)) e.key: e.value};
    debugPrint(jsonEncode(clean));
  }
}

DateTime parseUtc(String iso) => DateTime.parse(iso).toUtc();

String hm(DateTime local) => DateFormat('h:mm a').format(local);
String hm24(DateTime local) => DateFormat('HH:mm').format(local);
String dayMonth(DateTime local) => DateFormat('d MMM yyyy').format(local);
String dayLong(DateTime local) => DateFormat('EEE, d MMM yyyy').format(local);
String dateTimeShort(DateTime local) => DateFormat('d MMM, h:mm a').format(local);

String partOfDay(DateTime local) {
  final h = local.hour;
  if (h >= 4 && h < 12) return 'morning';
  if (h >= 12 && h < 16) return 'afternoon';
  if (h >= 16 && h < 20) return 'evening';
  return 'night';
}

const weekdayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

String relativeTime(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final d = n.difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return DateFormat('d MMM').format(t.toLocal());
}

/// Stable 31-bit notification id from a string key (FNV-1a).
int stableId(String key) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(key)) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h & 0x7FFFFFFF;
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
}

extension on String {
  Iterable<String> get characters => runes.map(String.fromCharCode);
}
