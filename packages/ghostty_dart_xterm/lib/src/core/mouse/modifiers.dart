/// The modifier keys held during a mouse event.
///
/// From xterm2.
class TerminalMouseModifiers {
  /// Creates a set of modifiers, none by default.
  const TerminalMouseModifiers({
    this.shift = false,
    this.alt = false,
    this.control = false,
  });

  /// No modifiers.
  static const none = TerminalMouseModifiers();

  /// Whether Shift is held.
  final bool shift;

  /// Whether Alt (Option on macOS) is held.
  final bool alt;

  /// Whether Control is held.
  final bool control;

  /// What the modifiers add to the button in a mouse report.
  int get reportOffset => (shift ? 4 : 0) + (alt ? 8 : 0) + (control ? 16 : 0);
}
