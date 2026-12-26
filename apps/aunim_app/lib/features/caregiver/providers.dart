import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/session.dart';

/// GET any caregiver API path; invalidate with `ref.invalidate(apiGet(path))` after writes.
final apiGet = FutureProvider.autoDispose.family<dynamic, String>(
  (ref, path) => Api.instance.get(path),
);

final patientsProvider = FutureProvider.autoDispose<List<Json>>((ref) async {
  ref.watch(sessionProvider.select((s) => s.caregiver?['id']));
  return (await Api.instance.get('/v1/patients') as List).cast<Json>();
});

/// The patient the caregiver is working on (first linked patient if none selected yet).
final currentPatientProvider = FutureProvider.autoDispose<Json?>((ref) async {
  final list = await ref.watch(patientsProvider.future);
  if (list.isEmpty) return null;
  final id = ref.watch(sessionProvider.select((s) => s.patientId));
  return list.firstWhere((p) => p['id'] == id, orElse: () => list.first);
});

String pp(Json patient, String path) => '/v1/patients/${patient['id']}$path';

bool canWrite(Json patient) =>
    patient['role'] == 'admin' || patient['role'] == 'editor';
bool isAdmin(Json patient) => patient['role'] == 'admin';
