// The code of doc/state_and_memory.md.
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';

Uint8List save(VtTerminal terminal) {
  // #region save
  final Uint8List snapshot = terminal.encodeSnapshot();
  // #endregion save
  return snapshot;
}

VtTerminal restore(Uint8List snapshot) {
  // #region restore
  final decoder = SnapshotDecoder(snapshot);
  final terminal = decoder.decode(); // yours: dispose it when done
  decoder.dispose();
  // #endregion restore
  return terminal;
}

Future<VtTerminal> restoreInSteps(
  Uint8List snapshot,
  void Function(VtTerminal terminal) show,
) async {
  // #region restore-steps
  final decoder = SnapshotDecoder(snapshot);
  final terminal = decoder.ready(); // the screen, ready to draw
  show(terminal);
  while (decoder.next() != null) {
    await Future<void>.delayed(Duration.zero); // let the app draw
  }
  decoder.dispose();
  // #endregion restore-steps
  return terminal;
}

void compressWhenIdle(VtTerminal terminal, void Function() later) {
  // #region compress
  // Call it when nothing has been written for a while.
  if (terminal.compress() == CompressionResult.pending) later();
  // #endregion compress
}

void memory(VtTerminal terminal) {
  // #region memory
  final bytes = terminal.memoryUsage.primary.residentBytes;
  print('${bytes ~/ 1024} KiB');
  // #endregion memory
}
