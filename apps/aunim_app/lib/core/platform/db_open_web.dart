import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:sqlite3/wasm.dart';

/// Web: prefer drift's worker-based storage (OPFS / shared IndexedDB). Some embedded or locked-down browsers block
/// network fetches from workers; then run SQLite (WASM) on the main thread with IndexedDB persistence instead.
QueryExecutor openDeviceDb(String name) => LazyDatabase(() async {
      final wasm = Uri.base.resolve('sqlite3.wasm');
      try {
        final result = await WasmDatabase.open(
          databaseName: name,
          sqlite3Uri: wasm,
          driftWorkerUri: Uri.base.resolve('drift_worker.js'),
        ).timeout(const Duration(seconds: 8));
        return result.resolvedExecutor;
      } catch (_) {
        final sqlite3 = await WasmSqlite3.loadFromUrl(wasm);
        final fs = await IndexedDbFileSystem.open(dbName: '${name}_main');
        sqlite3.registerVirtualFileSystem(fs, makeDefault: true);
        return WasmDatabase(sqlite3: sqlite3, path: '/$name.db', fileSystem: fs);
      }
    });
