/// The web side of `../load.dart`.
library;

import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'bindings.g.dart';
import 'ffi.dart';
import 'module.dart';

@JS('crypto.getRandomValues')
external JSUint8Array _getRandomValues(JSUint8Array array);

/// Loads the WebAssembly module from [bytes], or by fetching [url].
Future<void> loadLibrary({Uri? url, Uint8List? bytes}) async {
  if (isModuleLoaded) return;
  await loadModule(
    bytes: bytes,
    url: () => Uri.base.resolveUri(url ?? Uri(path: 'ghostty-vt.wasm')),
  );
  installPlatformRandomSource();
}

NativeCallable<GhosttySysRandomSecureFnFunction>? _platformRandom;

/// Gives the library the browser's secure random source. Unlike a native
/// build, the module has none of its own.
void installPlatformRandomSource() {
  final callable = _platformRandom ??= NativeCallable.isolateLocal(
    _fillRandom,
    exceptionalReturn: false,
  );
  ghostty_sys_set(
    GhosttySysOption.GHOSTTY_SYS_OPT_RANDOM_SECURE,
    callable.nativeFunction.cast(),
  );
}

bool _fillRandom(Pointer<Void> _, Pointer<Uint8> buffer, int length) {
  // getRandomValues takes at most 65,536 bytes.
  for (var offset = 0; offset < length; offset += 65536) {
    final chunk = Uint8List(math.min(65536, length - offset)).toJS;
    (buffer + offset)
        .asTypedList(chunk.toDart.length)
        .setAll(0, _getRandomValues(chunk).toDart);
  }
  return true;
}
