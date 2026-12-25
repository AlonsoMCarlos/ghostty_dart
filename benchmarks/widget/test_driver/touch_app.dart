// The app of `mise run test:android`: a terminal with a long scrollback.
// touch_test.dart touches it through adb, as a finger would, and asks it
// what happened.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

const _lines = 400;

final _typed = <int>[];
final _controller = VtTerminalController(onOutput: _typed.addAll);
final _view = GlobalKey<VtTerminalViewState>();

void main() {
  // Text entry emulation would replace the soft keyboard under test.
  enableFlutterDriverExtension(
    handler: (_) async => jsonEncode(_state()),
    enableTextEntryEmulation: false,
  );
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
        child: VtTerminalView(key: _view, controller: _controller),
      ),
    ),
  );
}

/// Lengths are device pixels, which is what `adb shell input` takes.
Map<String, Object?> _state() {
  final view = _view.currentState!;
  final media = View.of(view.context);
  final dpr = media.devicePixelRatio;
  List<double> pixels(Rect rect) => [
    for (final side in [rect.left, rect.top, rect.right, rect.bottom])
      side * dpr,
  ];
  return {
    'library': libghosttyVtVersion,
    'width': media.physicalSize.width,
    'height': media.physicalSize.height,
    'keyboard': media.viewInsets.bottom,
    'cols': _controller.cols,
    'rows': _controller.rows,
    'offset': _controller.scrollbar.offset,
    'atBottom': _controller.scrollbar.isAtBottom,
    'cell': pixels(view.globalCellRect(const GridPoint.viewport(0, 0))),
    'selected': _controller.selectedText,
    'handles': [for (final rect in _handles()) pixels(rect)],
    'typed': utf8.decode(_typed, allowMalformed: true),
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
