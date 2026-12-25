import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url);

/// Whether [path] is served, assumed for everything under `test/`.
bool fileExists(String path) => path.startsWith('test/');

/// The bytes of [path], relative to the package root.
Future<Uint8List> readFile(String path) async {
  final response = await _fetch(path.replaceFirst('test/', '/')).toDart;
  if (!response.ok) throw StateError('$path is not served');
  return (await response.arrayBuffer().toDart).toDart.asUint8List();
}

/// Lets text use the fonts a test loads. The web's test environment draws
/// every other family with its own font.
void allowLoadedFonts() => ui_web.TestEnvironment.setUp(
  const ui_web.TestEnvironment(
    ignorePlatformMessages: true,
    disableFontFallbacks: true,
    keepSemanticsDisabledOnUpdate: true,
    defaultToTestUrlStrategy: true,
  ),
);

/// Always `null`: a browser has no environment.
String? environmentVariable(String name) => null;

/// Always false: the module is built for no operating system.
bool get isMacOSBuild => false;
