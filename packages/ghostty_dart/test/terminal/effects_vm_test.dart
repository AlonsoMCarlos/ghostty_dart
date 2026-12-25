// Lifetime of the terminal callbacks where only the VM can show it: isolates
// that must still exit, and garbage collection.

@TestOn('vm')
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart/src/core/internal.dart';
import 'package:test/test.dart';

import '../support/terminal_support.dart';
import 'effects_support.dart';

/// Creates a terminal with every callback set and a [bells] counter, uses
/// it, and drops it without dispose. Returns weak references to it and to
/// its native handle (the object whose finalizer frees the native memory).
(WeakReference<VtTerminal>, WeakReference<Object>) _forgottenTerminal(
  List<int> bells,
) {
  final terminal = VtTerminal(cols: 10, rows: 2);
  setEveryCallback(terminal);
  terminal.onBell = () => bells.add(1);
  writeText(terminal, '\x07\x1b[c');
  return (WeakReference(terminal), WeakReference(handleOf(terminal)));
}

/// Isolate entry: leaves a terminal with callbacks undisposed and returns.
void _leakTerminalAndReturn(SendPort done) {
  final terminal = VtTerminal(cols: 10, rows: 2);
  setEveryCallback(terminal);
  writeText(terminal, '\x07');
  done.send(terminal.isDisposed);
}

void main() {
  group('callable lifetime', () {
    test('callables do not keep an isolate alive', () async {
      final exit = ReceivePort();
      final done = ReceivePort();
      await Isolate.spawn(
        _leakTerminalAndReturn,
        done.sendPort,
        onExit: exit.sendPort,
      );
      expect(await done.first, isFalse);
      // With keepIsolateAlive the isolate would never exit: an open
      // NativeCallable is a keep-alive port.
      await exit.first.timeout(const Duration(seconds: 10));
    });

    test('a forgotten terminal with callbacks is garbage collected', () {
      final bells = <int>[];
      final (terminal, handle) = _forgottenTerminal(bells);
      expect(bells, [1]);
      // No VM-service GC hook without a new dependency: allocate until the
      // GC runs. A strong capture in any callable would make this loop
      // exhaust its budget.
      var garbage = <Object>[];
      for (var i = 0; i < 2000 && handle.target != null; i++) {
        garbage = [for (var j = 0; j < 64; j++) Uint8List(1 << 16)];
      }
      expect(garbage, isNotEmpty);
      expect(terminal.target, isNull);
      expect(handle.target, isNull, reason: 'native terminal not finalized');
    });
  });
}
