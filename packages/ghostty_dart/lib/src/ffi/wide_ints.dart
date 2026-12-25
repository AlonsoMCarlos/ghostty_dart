/// The few C functions that take a 64-bit value.
///
/// Compiled to JavaScript, a Dart int is exact only up to 2^53, so a packed
/// cell or row cannot travel through one. These take the address of the value
/// instead, and the web side reads it as a `BigInt`.
library;

export 'native/wide_ints.dart'
    if (dart.library.js_interop) 'web/wide_ints.dart';
