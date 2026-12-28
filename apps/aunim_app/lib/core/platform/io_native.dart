import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

const bool hasFileSystem = true;

Future<List<int>> readFileBytes(String path) => File(path).readAsBytes();

Future<Directory> _cacheDir() async {
  // App-private storage (T7.2): not visible to other apps, removed on revocation wipe.
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/aunim_media');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

Future<String?> writeCacheFile(String name, List<int> bytes) async {
  final f = File('${(await _cacheDir()).path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}

Future<bool> fileExists(String path) => File(path).exists();

Future<void> deleteCacheDir() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/aunim_media');
  try {
    await dir.delete(recursive: true);
  } on PathNotFoundException {
    // Concurrent revocation requests may already have removed this directory.
  }
}

ImageProvider? fileImage(String path) => FileImage(File(path));
