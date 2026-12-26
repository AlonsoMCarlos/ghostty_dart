import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';

/// Lets the program copy to and paste from the user's clipboard through
/// xterm2's `onClipboardStore` and `onClipboardQuery`.
///
/// Never exported.
///
/// libghostty-vt decodes the requests (OSC 52, iTerm2's `Copy`, Kitty's
/// OSC 5522) and writes each answer itself, as soon as the callback returns.
/// xterm2's query may answer later, so for a [Future] the engine's empty
/// answer is held back ([_hold]) and sent once the text is known.
final class ClipboardBridge {
  /// Serves the requests of [vt].
  ///
  /// [send] writes to the program; [defer] runs a callback once the write that
  /// caused it is over.
  ClipboardBridge(this.vt, {required this.send, required this.defer}) {
    // Here, not in the terminal's output: that is queued until the write is
    // over, when nothing tells which reply answers which read.
    final reply = vt.onWritePty;
    final self = WeakReference(this);
    vt.onWritePty = (data) {
      if (!(self.target?._hold(data) ?? false)) reply?.call(data);
    };
  }

  /// The terminal whose program asks.
  final VtTerminal vt;

  /// Writes to the program.
  final void Function(String data) send;

  /// Runs a callback after the current write.
  final void Function(void Function() callback) defer;

  /// The text to come of the read that the engine is about to answer: it
  /// sends its reply right after asking, before anything else.
  Future<String?>? _late;

  void Function(String selector, String text)? _onStore;
  FutureOr<String?> Function(String selector)? _onQuery;

  /// `Terminal.onClipboardStore`; `null` refuses every write.
  void Function(String selector, String text)? get onStore => _onStore;
  set onStore(void Function(String selector, String text)? callback) {
    _onStore = callback;
    // The native callables are GC roots: capture the bridge weakly.
    final self = WeakReference(this);
    vt.onClipboardWrite = callback == null
        ? null
        : (request) => self.target?._store(request);
  }

  /// `Terminal.onClipboardQuery`; `null` answers no read.
  FutureOr<String?> Function(String selector)? get onQuery => _onQuery;
  set onQuery(FutureOr<String?> Function(String selector)? callback) {
    _onQuery = callback;
    final self = WeakReference(this);
    vt.onClipboardRead = callback == null
        ? null
        : (request) => self.target?._answer(request);
  }

  ClipboardWriteReply _store(ClipboardWriteRequest request) {
    final selector = _selector(request.location);
    final String text;
    if (request.isClear) {
      text = '';
    } else {
      final content = request.contents
          .where((content) => content.mimeType.startsWith('text/plain'))
          .firstOrNull;
      if (selector == null || content == null) {
        return const ClipboardWriteReply(ClipboardWriteResult.unsupported);
      }
      try {
        text = utf8.decode(content.data);
      } on FormatException {
        return const ClipboardWriteReply(ClipboardWriteResult.invalidData);
      }
    }
    if (selector != null) defer(() => _onStore?.call(selector, text));
    return ClipboardWriteReply.success;
  }

  ClipboardReadReply? _answer(ClipboardReadRequest request) {
    if (request.mimeTypes.isEmpty) {
      // Kitty only asks what there is, which needs no permission.
      return const ClipboardReadReply(availableTypes: ['text/plain']);
    }
    final selector = _selector(request.location);
    if (selector == null || !request.mimeTypes.contains('text/plain')) {
      return null;
    }
    switch (_onQuery?.call(selector)) {
      case final Future<String?> answer:
        _late = answer;
        return null;
      case final String? answer:
        return answer == null ? null : ClipboardReadReply.text(answer);
    }
  }

  /// Whether [reply], which the engine is sending to the program, is the
  /// empty answer of a read whose text comes later: it must not be sent.
  bool _hold(Uint8List reply) {
    final answer = _late;
    if (answer == null) return false;
    _late = null;
    if (!_startsWith(reply, '\x1b]52;')) {
      // The Kitty protocol has been told EPERM, and has no late answer.
      answer.ignore();
      return false;
    }
    unawaited(_sendLater(answer, latin1.decode(reply)));
    return true;
  }

  /// Sends [emptyReply] with the text of [answer] in it. A failed or refused
  /// read sends it empty, so the program does not wait for ever.
  Future<void> _sendLater(Future<String?> answer, String emptyReply) async {
    String? text;
    try {
      text = await answer;
    } finally {
      if (!vt.isDisposed) {
        final payload = base64.encode(utf8.encode(text ?? ''));
        final end = emptyReply.length - (emptyReply.endsWith('\x07') ? 1 : 2);
        send(emptyReply.replaceRange(end, end, payload));
      }
    }
  }

  static bool _startsWith(Uint8List data, String prefix) {
    if (data.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (data[i] != prefix.codeUnitAt(i)) return false;
    }
    return true;
  }

  /// xterm2's name of [location]: it has one for both X11 selections.
  static String? _selector(ClipboardLocation location) => switch (location) {
    ClipboardLocation.standard => 'c',
    ClipboardLocation.selection || ClipboardLocation.primary => 's',
    ClipboardLocation.unknown => null,
  };
}
