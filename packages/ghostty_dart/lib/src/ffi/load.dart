/// `loadLibrary`: makes the bindings usable, which only takes work on the web.
library;

export 'native/load.dart' if (dart.library.js_interop) 'web/load.dart';
