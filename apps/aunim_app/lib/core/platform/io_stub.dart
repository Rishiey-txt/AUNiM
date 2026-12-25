import 'package:flutter/widgets.dart';

const bool hasFileSystem = false;

Future<List<int>> readFileBytes(String path) async => <int>[];
Future<String?> writeCacheFile(String name, List<int> bytes) async => null;
Future<bool> fileExists(String path) async => false;
Future<void> deleteCacheDir() async {}
ImageProvider? fileImage(String path) => null;
