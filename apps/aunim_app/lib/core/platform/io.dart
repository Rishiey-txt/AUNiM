// Platform file access. Native builds use dart:io; the web build gets no-op stubs (browser cache only).
export 'io_stub.dart' if (dart.library.io) 'io_native.dart';
