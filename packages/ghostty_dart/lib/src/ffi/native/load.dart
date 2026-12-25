/// The native side of `../load.dart`.
library;

import 'dart:typed_data';

/// Does nothing: the build hook ships the library, and the first call into
/// it loads it.
Future<void> loadLibrary({Uri? url, Uint8List? bytes}) async {}

/// Does nothing: a native library has its own secure random source.
void installPlatformRandomSource() {}
