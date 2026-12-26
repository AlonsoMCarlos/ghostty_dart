// The app of `mise run test:android` and `test:ios`: a terminal with a long
// scrollback. touch_test.dart touches it through adb and TouchTest.swift
// through XCUITest, as a finger would, and they ask it what happened.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

const _lines = 400;

final _typed = <int>[];
final _typedAt = <int>[];
final _clock = Stopwatch()..start();
final _controller = VtTerminalController(
  onOutput: (bytes) {
    _typed.addAll(bytes);
    _typedAt.add(_clock.elapsedMilliseconds);
  },
);
final _view = GlobalKey<VtTerminalViewState>();
var _touched = 0.0;
var _finger = 0.0;
var _lifts = 0;

void main() {
  if (Platform.isIOS) {
    WidgetsFlutterBinding.ensureInitialized();
    unawaited(_serveState());
  } else {
    // Text entry emulation would replace the soft keyboard under test.
    enableFlutterDriverExtension(
      handler: (_) async => jsonEncode(_state()),
      enableTextEntryEmulation: false,
    );
  }
  _controller.write(
    [for (var i = 0; i < _lines; i++) 'line$i alpha beta gamma'].join('\r\n'),
  );
  runApp(
    WidgetsApp(
      color: const Color(0xFF000000),
      debugShowCheckedModeBanner: false,
      builder: (context, _) => Padding(
        padding:
            MediaQuery.paddingOf(context) + MediaQuery.viewInsetsOf(context),
        child: Listener(
          onPointerDown: (event) => _touched = event.position.dy,
          onPointerUp: (event) {
            _finger = event.position.dy - _touched;
            _lifts++;
          },
          child: VtTerminalView(key: _view, controller: _controller),
        ),
      ),
    ),
  );
}

/// For XCUITest, which is not written in Dart. The simulator shares the
/// computer's network.
Future<void> _serveState() async {
  await for (final request in await HttpServer.bind('127.0.0.1', 8317)) {
    request.response.write(jsonEncode(_state()));
    await request.response.close();
  }
}

/// Lengths are what the touches are given in: device pixels for `adb shell
/// input`, and points for XCUITest.
Map<String, Object?> _state() {
  final view = _view.currentState!;
  final media = View.of(view.context);
  final dpr = Platform.isIOS ? 1.0 : media.devicePixelRatio;
  List<double> pixels(Rect rect) => [
    for (final side in [rect.left, rect.top, rect.right, rect.bottom])
      side * dpr,
  ];
  return {
    'library': libghosttyVtVersion,
    'width': media.physicalSize.width / media.devicePixelRatio * dpr,
    'height': media.physicalSize.height / media.devicePixelRatio * dpr,
    'keyboard': media.viewInsets.bottom / media.devicePixelRatio * dpr,
    'cols': _controller.cols,
    'rows': _controller.rows,
    'offset': _controller.scrollbar.offset,
    'atBottom': _controller.scrollbar.isAtBottom,
    'cell': pixels(view.globalCellRect(const GridPoint.viewport(0, 0))),
    'selected': _controller.selectedText,
    'handles': [for (final rect in _handles()) pixels(rect)],
    'finger': _finger * dpr,
    'lifts': _lifts,
    'typed': utf8.decode(_typed, allowMalformed: true),
    'typedAt': _typedAt,
    'lifecycle': WidgetsBinding.instance.lifecycleState?.name,
  };
}

/// Where the selection handles are, start first.
List<Rect> _handles() {
  final found = <Rect>[];
  void visit(Element element) {
    if (element.widget.key is ValueKey<TextSelectionHandleType>) {
      final box = element.renderObject! as RenderBox;
      found.add(box.localToGlobal(Offset.zero) & box.size);
    } else {
      element.visitChildren(visit);
    }
  }

  _view.currentContext!.visitChildElements(visit);
  return found;
}
