import 'package:ghostty_dart/ghostty_dart.dart';

/// Whether the loaded libghostty-vt has what 1.1.0 added
/// ([VtTerminal.isMouseShiftCaptured], [TerminalMode.win32Input] and the
/// `win32Input` encoder option).
///
/// `ghostty_dart` also loads a 1.0.x library (its `source: system` option),
/// where reading them throws. Never exported.
final bool hasLibghosttyVt11 = () {
  final info = libghosttyVtBuildInfo;
  // A 1.1.0 development build may predate any of them.
  if (info.minor == 1 && info.patch == 0) return info.preRelease.isEmpty;
  return info.minor >= 1;
}();
