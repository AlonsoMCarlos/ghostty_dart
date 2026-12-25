// Runs around every test file in this directory (flutter_test picks it up
// by name).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The web's test server serves package files, not the app's assets that
  // ensureVtInitialized() reads. Native platforms ignore the URL.
  await loadVtLibrary(
    url: Uri.parse('/packages/ghostty_dart/assets/ghostty-vt.wasm'),
  );
  await testMain();
}
