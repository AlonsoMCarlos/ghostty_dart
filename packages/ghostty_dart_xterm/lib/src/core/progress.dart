/// What a [TerminalProgressReport] says about the task.
///
/// From xterm2.
enum TerminalProgressState {
  /// There is no task any more: remove the progress bar.
  remove,

  /// The task advances.
  set,

  /// The task failed.
  error,

  /// The task runs, without saying how far it is.
  indeterminate,

  /// The task is paused or needs attention.
  pause,
}

/// The progress of a task, which a program reports with OSC 9;4.
///
/// See `Terminal.onProgressReport`. From xterm2.
final class TerminalProgressReport {
  /// A report of [state], at [progress] percent.
  const TerminalProgressReport({required this.state, this.progress});

  /// What the program says about the task.
  final TerminalProgressState state;

  /// How far the task is, from 0 to 100, or `null` if the program did not
  /// say.
  final int? progress;
}
