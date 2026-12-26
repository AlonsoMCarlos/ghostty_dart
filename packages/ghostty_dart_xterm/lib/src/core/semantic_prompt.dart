/// What the shell is writing, as its integration marks it with OSC 133.
///
/// From xterm2.
enum TerminalSemanticPromptContent {
  /// The output of a command.
  output,

  /// The prompt.
  prompt,

  /// The command that the user types.
  input,
}

/// Which prompt a shell draws.
///
/// From xterm2.
enum TerminalSemanticPromptKind {
  /// The prompt before each command.
  initial,

  /// A prompt at the right edge of the line (zsh's `RPROMPT`).
  right,

  /// A prompt on another line of the same command, which can still be
  /// edited.
  continuation,

  /// A prompt on another line of the same command (bash's `PS2`).
  secondary,
}

/// Where the shell of a terminal is, as its integration last reported it with
/// OSC 133.
///
/// See `Terminal.onSemanticPrompt`. From xterm2, without the options that
/// libghostty-vt does not report (`aid`, `click_events`, `redraw`,
/// `special_key`).
final class TerminalSemanticPromptState {
  /// Creates a state.
  const TerminalSemanticPromptState({
    required this.content,
    this.lastCommandExitCode,
    this.promptKind,
    this.commandLine,
  });

  /// What the shell writes from here on.
  final TerminalSemanticPromptContent content;

  /// The exit code of the last command that finished, or `null` if there is
  /// none or the shell did not say.
  final int? lastCommandExitCode;

  /// Which prompt it is, while [content] is
  /// [TerminalSemanticPromptContent.prompt].
  final TerminalSemanticPromptKind? promptKind;

  /// The command that starts running, if the shell told it.
  final String? commandLine;
}
