/// The raw libghostty-vt bindings of the current platform: ffigen's for
/// native platforms, and on the web the ones `tool/web_bindings.dart` derives
/// from them for the wasm32 module.
library;

export 'bindings.g.dart' if (dart.library.js_interop) 'web/bindings.g.dart';
