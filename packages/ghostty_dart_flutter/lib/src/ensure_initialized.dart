/// Loads libghostty-vt in a Flutter app.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

/// Loads libghostty-vt.
///
/// **An app that runs on the web must await this before it creates a
/// `VtTerminalController`** or uses `package:ghostty_dart`:
///
/// ```dart
/// Future<void> main() async {
///   await ensureVtInitialized();
///   runApp(const MyApp());
/// }
/// ```
///
/// A browser can only load a WebAssembly module asynchronously, while the
/// API of these packages is synchronous. The module travels with the app as
/// an asset that only web builds include, so there is nothing to serve or
/// configure. On native platforms the library loads on first use and this
/// only checks its version, so the same `main` works everywhere.
///
/// It also calls [WidgetsFlutterBinding.ensureInitialized], which reading an
/// asset needs. Calling it again does nothing. To load the module from
/// somewhere else, call [loadVtLibrary] instead.
///
/// Throws [IncompatibleLibraryException] if the library is not a supported
/// version, and [FlutterError] if the asset cannot be fetched.
///
/// {@category getting-started}
Future<void> ensureVtInitialized() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb) return loadVtLibrary();
  final module = await rootBundle.load(_webModule);
  await loadVtLibrary(bytes: Uint8List.sublistView(module));
}

/// The module `package:ghostty_dart` ships, an asset of this package.
const _webModule = 'packages/ghostty_dart/assets/ghostty-vt.wasm';
