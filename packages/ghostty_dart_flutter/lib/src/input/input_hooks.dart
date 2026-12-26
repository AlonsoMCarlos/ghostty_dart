/// @docImport '../view/terminal_view.dart';
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

/// Called for a key press or repeat before the view encodes it (see
/// [VtTerminalView.onTerminalKey]).
///
/// [modifiers] are the event's effective modifiers, including the ones
/// latched on a `VtTerminalKeyToolbar`. Return `null` to let the view
/// handle the key as usual; return a string to consume the key and send
/// that string to the program instead (an empty string sends nothing and
/// leaves the key to the rest of the app).
///
/// {@category keyboard-and-text-input}
typedef VtTerminalKeyHook =
    String? Function(KeyEvent event, KeyModifiers modifiers);

/// Called with text the view is about to send to the program (see
/// [VtTerminalView.onTerminalText]).
///
/// Return `null` to send [text] unchanged, or the string to send instead
/// (empty: send nothing).
///
/// {@category keyboard-and-text-input}
typedef VtTerminalTextHook = String? Function(String text);

/// Decides whether a mouse event is reported to the program (see
/// [VtTerminalView.mouseReportFilter]).
///
/// Return `false` to handle it as if the program did not track the mouse.
///
/// {@category touch-mouse-and-scrolling}
typedef VtTerminalMouseFilter = bool Function(VtMouseEvent event);

/// Called for a mouse event about to be reported, before the view encodes
/// it (see [VtTerminalView.onTerminalMouse]).
///
/// [cell] is the viewport cell under the pointer. Return `null` to encode
/// and send [event] as usual, or the string to send instead (empty: send
/// nothing).
///
/// {@category touch-mouse-and-scrolling}
typedef VtTerminalMouseHook =
    String? Function(VtMouseEvent event, GridPoint cell);

/// Where a scroll over the terminal is (see
/// [VtTerminalView.onTerminalScroll]).
///
/// {@category touch-mouse-and-scrolling}
enum VtTerminalScrollPhase {
  /// A finger, a stylus or a trackpad began to scroll; no rows yet.
  start,

  /// The finger moved, or a wheel turned (a wheel has only this phase).
  update,

  /// The content keeps moving after the finger lifted.
  inertia,

  /// The scroll that began with [start] is over, its inertia included.
  end,
}

/// One step of a scroll over the terminal (see
/// [VtTerminalView.onTerminalScroll]).
///
/// {@category touch-mouse-and-scrolling}
@immutable
final class VtTerminalScrollEvent {
  /// A step of [rows] rows at [cell].
  const VtTerminalScrollEvent({
    required this.phase,
    required this.rows,
    required this.cell,
    required this.kind,
    this.modifiers = KeyModifiers.none,
  });

  /// Where the scroll is.
  final VtTerminalScrollPhase phase;

  /// The rows to scroll by: negative towards older output (the finger moves
  /// down), positive towards newer. 0 in [VtTerminalScrollPhase.start] and
  /// [VtTerminalScrollPhase.end], and never 0 in between.
  final int rows;

  /// The viewport cell under the pointer.
  final GridPoint cell;

  /// The device that scrolls.
  final PointerDeviceKind kind;

  /// The modifier keys held during the step, which go into the reports the
  /// program gets.
  final KeyModifiers modifiers;

  @override
  String toString() =>
      'VtTerminalScrollEvent(${phase.name}, rows: $rows, '
      'cell: $cell, kind: ${kind.name}, modifiers: $modifiers)';
}

/// Called with every step of a scroll before it does anything (see
/// [VtTerminalView.onTerminalScroll]).
///
/// Return `true` to consume it: its rows then go nowhere.
///
/// {@category touch-mouse-and-scrolling}
typedef VtTerminalScrollHook = bool Function(VtTerminalScrollEvent event);
