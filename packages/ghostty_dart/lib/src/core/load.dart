/// Loading libghostty-vt before first use, which only the web needs.
library;

import 'dart:typed_data';

import '../ffi/load.dart';
import 'library_info.dart';

/// Loads libghostty-vt.
///
/// **On the web, await this before using anything else of this package**; on
/// native platforms the library loads by itself, so this only checks its
/// version.
///
/// A browser loads a WebAssembly module asynchronously, while this package's
/// API is synchronous, so it cannot load the module on first use:
///
/// ```dart
/// Future<void> main() async {
///   await loadVtLibrary(url: Uri.parse('ghostty-vt.wasm'));
///   final terminal = VtTerminal(cols: 80, rows: 24);
/// }
/// ```
///
/// The module is libghostty-vt's official `ghostty-vt.wasm`. This package
/// ships the version it was built against, at
/// `package:ghostty_dart/assets/ghostty-vt.wasm`; serve that file. [url] is
/// where it is served, relative to the page, by default `ghostty-vt.wasm`.
/// Pass [bytes] instead if you already have the module's contents. Native
/// platforms ignore both. In a Flutter app, `ensureVtInitialized` of
/// `package:ghostty_dart_flutter` does all of this for you.
///
/// Calling it again while it loads, or after, does nothing. After a failure
/// it can be called again.
///
/// Throws [IncompatibleLibraryException] if the library is not a supported
/// version, and [StateError] if the module cannot be fetched.
///
/// {@category web}
Future<void> loadVtLibrary({Uri? url, Uint8List? bytes}) =>
    _loading ??= _load(url, bytes);

Future<void>? _loading;

Future<void> _load(Uri? url, Uint8List? bytes) async {
  try {
    await loadLibrary(url: url, bytes: bytes);
    ensureCompatibleLibrary();
  } catch (_) {
    _loading = null;
    rethrow;
  }
}
