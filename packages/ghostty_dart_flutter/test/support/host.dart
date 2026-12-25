// What the tests need from the machine: files, the environment and the OS.
// A browser only has the files under test/, which `flutter test` serves.

export 'host_web.dart' if (dart.library.io) 'host_io.dart';
