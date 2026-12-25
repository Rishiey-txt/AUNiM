// Opens the device database. Web builds add a main-thread fallback (see db_open_web.dart).
export 'db_open_native.dart' if (dart.library.js_interop) 'db_open_web.dart';
