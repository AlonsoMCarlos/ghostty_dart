// Loads libghostty-vt for a test file. Every test file awaits this first: on
// the web the module must be there before any call, even one made while the
// tests are being declared.

import 'package:ghostty_dart/ghostty_dart.dart';

/// Loads the module the package ships, which `dart test` serves with the
/// package's `lib/`. On native platforms it only checks the version.
Future<void> loadForTest() => loadVtLibrary(
  url: Uri.parse('packages/ghostty_dart/assets/ghostty-vt.wasm'),
);
