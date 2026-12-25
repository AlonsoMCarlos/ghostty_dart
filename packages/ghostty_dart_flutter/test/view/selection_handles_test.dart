// The handles of a selection made by touch, through the whole view: 20 x 10
// cells of 10 x 10 px.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

import 'view_harness.dart';

const _start = ValueKey(TextSelectionHandleType.left);
const _end = ValueKey(TextSelectionHandleType.right);

/// A view with [text], and the word at [col], [row] selected by a long press.
Future<ViewHarness> _select(
  WidgetTester tester, {
  required String text,
  int col = 5,
  int row = 3,
  TextSelectionControls? controls,
  Widget Function(Widget view)? wrap,
}) async {
  setWindow(tester);
  final h = createViewHarness(tester);
  final view = VtTerminalView(
    key: h.viewKey,
    controller: h.controller,
    textStyle: viewStyle,
    selectionControls: controls,
  );
  await tester.pumpWidget(wrapView(wrap == null ? view : wrap(view)));
  h.controller.write(text);
  await tester.pump();
  await tester.longPressAt(h.cell(col, row));
  await tester.pump();
  return h;
}

Future<void> _drag(WidgetTester tester, Key handle, Offset by) async {
  final finger = await tester.startGesture(
    tester.getCenter(find.byKey(handle)),
  );
  // As a finger does, in several steps.
  for (var i = 0; i < 4; i++) {
    await finger.moveBy(by / 4);
  }
  await finger.up();
  await tester.pump();
}

void main() {
  const text = '\r\n\r\n\r\nalpha bravo charlie\r\ndelta';

  testWidgets('a long press shows them, and dragging moves either end', (
    tester,
  ) async {
    final h = await _select(tester, text: text, col: 8);
    expect(h.controller.selectedText, 'bravo');
    // longPressAt lifts the finger with a zero time stamp, which the view
    // takes for a tap.
    h.viewKey.currentState!.closeKeyboard();

    await _drag(tester, _end, const Offset(80, 0));
    expect(h.controller.selectedText, 'bravo charlie');
    await _drag(tester, _start, const Offset(-60, 0));
    expect(h.controller.selectedText, 'alpha bravo charlie');
    // A touch on a handle is not a tap on the terminal.
    await tester.tapAt(tester.getCenter(find.byKey(_end)));
    await tester.pump();
    expect(h.controller.selectedText, 'alpha bravo charlie');
    expect(h.viewKey.currentState!.hasInputConnection, isFalse);

    await tester.tapAt(h.cell(2, 8));
    await tester.pump();
    expect(h.controller.selectedText, isNull);
    expect(find.byKey(_start), findsNothing);
    expect(find.byKey(_end), findsNothing);
  });

  testWidgets('an end dragged past the other one keeps the other', (
    tester,
  ) async {
    final h = await _select(tester, text: text, col: 8);
    await _drag(tester, _end, const Offset(-100, 0));
    // From the first cell of "bravo" back to the first column.
    expect(h.controller.selectedText, 'alpha b');
    await _drag(tester, _end, const Offset(40, 0));
    expect(h.controller.selectedText, 'alpha bravo');
  });

  testWidgets('they follow the text and hide when it leaves the view', (
    tester,
  ) async {
    final h = await _select(tester, text: text, col: 8);
    final before = tester.getTopLeft(find.byKey(_end));
    // From row 4, seven more lines push the text up by two rows.
    h.controller.write('\r\n' * 7);
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(_end)), before - const Offset(0, 20));
    h.controller.write('\r\n' * 3);
    await tester.pump();
    expect(find.byKey(_start), findsNothing);
    expect(find.byKey(_end), findsNothing);
    h.controller.scrollViewport(const ViewportScroll.top());
    await tester.pump();
    expect(find.byKey(_start), findsOneWidget);
    expect(find.byKey(_end), findsOneWidget);
  });

  testWidgets('past the top edge the viewport scrolls into history', (
    tester,
  ) async {
    final lines = [for (var i = 0; i < 40; i++) 'line$i'].join('\r\n');
    final h = await _select(tester, text: lines, col: 2, row: 2);
    final offset = h.controller.scrollbar.offset;
    expect(h.controller.selectedText, 'line32');
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_start)),
    );
    await finger.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 250));
    await finger.up();
    expect(h.controller.scrollbar.offset, offset - 5);
    expect(h.controller.selectedText, startsWith('line25\nline26'));
    expect(h.controller.selectedText, endsWith('line32'));
    // Nothing keeps scrolling once the finger is up.
    await tester.pump(const Duration(seconds: 1));
    expect(h.controller.scrollbar.offset, offset - 5);
  });

  testWidgets('a view closed under the finger lets go of the terminal', (
    tester,
  ) async {
    final lines = [for (var i = 0; i < 40; i++) 'line$i'].join('\r\n');
    final h = await _select(tester, text: lines, col: 2, row: 2);
    final offset = h.controller.scrollbar.offset;
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_start)),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await finger.moveBy(const Offset(0, -60));
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    expect(h.controller.scrollbar.offset, offset);
    expect(h.controller.selectedText, 'line32');
  });

  testWidgets('a finger that trembles on the word keeps it whole', (
    tester,
  ) async {
    final h = await _select(tester, text: text, col: 8);
    final finger = await tester.startGesture(h.cell(8, 3));
    await tester.pump(kLongPressTimeout + kPressTimeout);
    await finger.moveBy(const Offset(1, 0));
    expect(h.controller.selectedText, 'bravo');
    await finger.moveTo(h.cell(14, 3));
    expect(h.controller.selectedText, 'bravo cha');
    await finger.up();
  });

  testWidgets('a handle wins the drag over an enclosing list', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final h = await _select(
      tester,
      text: text,
      col: 8,
      wrap: (view) => ListView(
        controller: scroll,
        children: [
          SizedBox(height: 100, child: view),
          const SizedBox(height: 500),
        ],
      ),
    );
    await _drag(tester, _end, const Offset(0, -30));
    expect(scroll.offset, 0);
    expect(h.controller.selectedText, isNot('bravo'));
  });

  testWidgets('a handle that would hang out of the view stays inside', (
    tester,
  ) async {
    final h = await _select(tester, text: '${'\r\n' * 9}word', col: 1, row: 9);
    expect(h.controller.selectedText, 'word');
    const view = Rect.fromLTWH(0, 0, 200, 100);
    for (final handle in [_start, _end]) {
      expect(view.contains(tester.getCenter(find.byKey(handle))), isTrue);
    }
    await _drag(tester, _end, const Offset(-20, 0));
    expect(h.controller.selectedText, 'wo');
  });

  testWidgets('a mouse selection has none', (tester) async {
    final h = await _select(tester, text: text, col: 8);
    expect(find.byKey(_end), findsOneWidget);
    final mouse = await tester.startGesture(
      h.cell(0, 3),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveTo(h.cell(5, 3));
    await mouse.up();
    await tester.pump();
    expect(h.controller.selectedText, 'alpha');
    expect(find.byKey(_end), findsNothing);
  });

  testWidgets('selectionControls draws them, or shows none', (tester) async {
    await _select(tester, text: text, controls: _BoxHandles());
    expect(find.byKey(const ValueKey('box')), findsNWidgets(2));
    await _select(tester, text: text, controls: emptyTextSelectionControls);
    expect(find.byKey(_end), findsNothing);
  });
}

class _BoxHandles extends EmptyTextSelectionControls {
  @override
  Size getHandleSize(double textLineHeight) => const Size(10, 10);

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) => const SizedBox.square(key: ValueKey('box'), dimension: 10);
}
