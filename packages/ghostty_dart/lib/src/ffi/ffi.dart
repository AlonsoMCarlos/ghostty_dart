/// The `dart:ffi` and `package:ffi` names this package uses, on every
/// platform.
///
/// Native platforms get the real libraries. The web has neither, so there the
/// same names come from `web/ffi.dart`, which implements them over the linear
/// memory and function table of libghostty-vt's WebAssembly module. The rest
/// of the package is written once, against these names.
library;

export 'native/ffi.dart' if (dart.library.js_interop) 'web/ffi.dart';
