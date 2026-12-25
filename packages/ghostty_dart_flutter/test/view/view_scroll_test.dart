// Scrolling with a finger through the whole view: the inertia after it
// lifts, the app's onTerminalScroll hook, and giving held rows back. The
// view is 20 x 10 cells of 10 x 10 px.

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

import 'view_harness.dart';

const _alternateScroll = '\x1b[?1049h\x1b[?1007h';
const _tracking = '\x1b[?1000h\x1b[?1006h';

Future<ViewHarness> _pump(
  WidgetTester tester, {
  VtTerminalScrollHook? onTerminalScroll,
  ScrollPhysics? scrollPhysics,
  int? maxProgramInertiaRows,
  void Function()? onTapUp,
}) async {
  setWindow(tester);
  final h = createViewHarness(tester);
  await h.pumpView(
    VtTerminalView(
      key: h.viewKey,
      controller: h.controller,
      textStyle: viewStyle,
      onTerminalScroll: onTerminalScroll,
      scrollPhysics: scrollPhysics,
      maxProgramInertiaRows: maxProgramInertiaRows,
      onTapUp: onTapUp == null ? null : (_, _) => onTapUp(),
    ),
  );
  return h;
}

/// Drags 60 px down (towards older output) and lifts the finger at
/// [speed] px/s; returns when it is up, with the inertia still to come.
Future<void> _fling(
  WidgetTester tester,
  ViewHarness h, {
  double speed = 2000,
}) => tester.flingFrom(h.cell(5, 2), const Offset(0, 60), speed);

int _count(String output, String sequence) =>
    sequence.allMatches(output).length;

void main() {
  group('inertia', () {
    testWidgets('keeps scrolling the scrollback after the finger lifts', (
      tester,
    ) async {
      final h = await _pump(tester);
      writeLines(h.controller, 1000);
      await _fling(tester, h);
      final released = h.controller.scrollbar.offset;
      await tester.pumpAndSettle();
      // Far more than a screen: the scrollback has no limit.
      expect(h.controller.scrollbar.offset, lessThan(released - 20));
      expect(h.takeOutput(), isEmpty);
    });

    testWidgets('a touch stops it, and is not a tap', (tester) async {
      var taps = 0;
      final h = await _pump(tester, onTapUp: () => taps++);
      writeLines(h.controller, 1000);
      await _fling(tester, h);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));

      final finger = await tester.startGesture(h.cell(5, 5));
      final stopped = h.controller.scrollbar.offset;
      await finger.up();
      await tester.pumpAndSettle();
      expect(h.controller.scrollbar.offset, stopped);
      expect(taps, 0);
      expect(h.viewKey.currentState!.hasInputConnection, isFalse);

      await tester.tapAt(h.cell(5, 5));
      expect(taps, 1);
      expect(h.viewKey.currentState!.hasInputConnection, isTrue);
    });

    testWidgets('sends a program one screen of arrows at most', (tester) async {
      final h = await _pump(tester);
      h.controller.write(_alternateScroll);
      await _fling(tester, h);
      h.takeOutput();
      await tester.pumpAndSettle();
      expect(_count(h.takeOutput(), '\x1b[A'), 10);
    });

    testWidgets('maxProgramInertiaRows caps wheel reports; 0 stops with the '
        'finger', (tester) async {
      for (final limit in [3, 0]) {
        final h = await _pump(tester, maxProgramInertiaRows: limit);
        h.controller.write(_tracking);
        await _fling(tester, h);
        h.takeOutput();
        await tester.pumpAndSettle();
        expect(_count(h.takeOutput(), '\x1b[<64;'), limit);
      }
    });

    testWidgets('stops when the user types', (tester) async {
      final h = await _pump(tester);
      writeLines(h.controller, 1000);
      await _fling(tester, h);
      await tester.pump(const Duration(milliseconds: 50));
      h.controller.sendText('x');
      await tester.pumpAndSettle();
      expect(h.controller.scrollbar.isAtBottom, isTrue);
    });

    testWidgets('does not reach a program that opens meanwhile', (
      tester,
    ) async {
      final h = await _pump(tester);
      writeLines(h.controller, 1000);
      await _fling(tester, h);
      await tester.pump(const Duration(milliseconds: 50));
      h.controller.write(_alternateScroll);
      await tester.pumpAndSettle();
      expect(h.takeOutput(), isEmpty);
    });

    testWidgets('NeverScrollableScrollPhysics turns drags off', (tester) async {
      final h = await _pump(
        tester,
        scrollPhysics: const NeverScrollableScrollPhysics(),
      );
      writeLines(h.controller, 1000);
      await _fling(tester, h);
      await tester.pumpAndSettle();
      expect(h.controller.scrollbar.isAtBottom, isTrue);
    });
  });

  group('onTerminalScroll', () {
    testWidgets('sees a drag from start to end, inertia included', (
      tester,
    ) async {
      final events = <VtTerminalScrollEvent>[];
      final h = await _pump(
        tester,
        onTerminalScroll: (event) {
          events.add(event);
          return false;
        },
      );
      writeLines(h.controller, 1000);
      final bottom = h.controller.scrollbar.offset;
      await _fling(tester, h);
      await tester.pumpAndSettle();

      final phases = [
        for (final (i, event) in events.indexed)
          if (i == 0 || events[i - 1].phase != event.phase) event.phase,
      ];
      expect(phases, VtTerminalScrollPhase.values);
      final rows = events.fold(0, (sum, event) => sum + event.rows);
      expect(h.controller.scrollbar.offset, bottom + rows);
      expect(events.map((e) => e.kind).toSet(), {PointerDeviceKind.touch});
      expect(events.last.cell, const GridPoint.viewport(5, 8));
    });

    testWidgets('ends at the edge of the scrollback', (tester) async {
      final events = <VtTerminalScrollEvent>[];
      final h = await _pump(
        tester,
        onTerminalScroll: (event) {
          events.add(event);
          return false;
        },
      );
      writeLines(h.controller, 20);
      await _fling(tester, h);
      await tester.pumpAndSettle();
      expect(h.controller.scrollbar.offset, 0);
      expect(events.last.phase, VtTerminalScrollPhase.end);
      expect(
        events.where((e) => e.phase == VtTerminalScrollPhase.inertia).length,
        lessThan(5),
      );
    });

    for (final (name, modes) in [
      ('the scrollback', ''),
      ('alternate-scroll arrows', _alternateScroll),
      ('wheel reports', _tracking),
      ('wheel reports on the alternate screen', '$_alternateScroll$_tracking'),
    ]) {
      testWidgets('consumes rows meant for $name, which scrollRows gives '
          'back', (tester) async {
        var held = 0;
        var calls = 0;
        final h = await _pump(
          tester,
          onTerminalScroll: (event) {
            calls++;
            held += event.rows;
            return true;
          },
        );
        writeLines(h.controller, 100);
        h.controller.write(modes);
        final bottom = h.controller.scrollbar.offset;
        await _fling(tester, h);
        await tester.pumpAndSettle();
        await sendWheel(tester, h.cell(3, 4), const Offset(0, -20));
        expect(held, lessThan(-20));
        expect(h.controller.scrollbar.offset, bottom);
        expect(h.takeOutput(), isEmpty);

        final before = calls;
        h.viewKey.currentState!.scrollRows(
          -2,
          cell: const GridPoint.viewport(3, 4),
        );
        expect(calls, before);
        final output = h.takeOutput();
        if (modes.contains(_tracking)) {
          expect(output, '\x1b[<64;4;5M' * 2);
        } else if (modes.isNotEmpty) {
          expect(output, '\x1b[A' * 2);
        } else {
          expect(output, isEmpty);
          expect(h.controller.scrollbar.offset, bottom - 2);
        }
      });
    }

    testWidgets('rows given back during the inertia do not stop it', (
      tester,
    ) async {
      var inertia = 0;
      final h = await _pump(
        tester,
        onTerminalScroll: (event) {
          if (event.phase == VtTerminalScrollPhase.inertia) inertia++;
          return true;
        },
      );
      h.controller.write(_alternateScroll);
      await _fling(tester, h);
      await tester.pump(const Duration(milliseconds: 16));
      h.viewKey.currentState!.scrollRows(-1);
      final before = inertia;
      await tester.pumpAndSettle();
      expect(inertia, greaterThan(before + 5));
      expect(h.takeOutput(), '\x1b[A');
    });

    testWidgets('sees the wheel and a trackpad over the scrollbar', (
      tester,
    ) async {
      final events = <(VtTerminalScrollPhase, int, PointerDeviceKind)>[];
      final h = await _pump(
        tester,
        onTerminalScroll: (event) {
          events.add((event.phase, event.rows, event.kind));
          return false;
        },
      );
      writeLines(h.controller, 12);
      await sendWheel(tester, h.cell(5, 5), const Offset(0, -10));
      await tester.pump();
      expect(events, [
        (VtTerminalScrollPhase.update, -1, PointerDeviceKind.mouse),
      ]);

      events.clear();
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      const thumb = Offset(197, 50);
      await pad.panZoomStart(thumb);
      await pad.panZoomUpdate(thumb, pan: const Offset(0, 10));
      await pad.panZoomEnd();
      expect(events, [
        (VtTerminalScrollPhase.start, 0, PointerDeviceKind.trackpad),
        (VtTerminalScrollPhase.update, -1, PointerDeviceKind.trackpad),
        (VtTerminalScrollPhase.end, 0, PointerDeviceKind.trackpad),
      ]);
      await tester.pumpAndSettle();
    });
  });
}
