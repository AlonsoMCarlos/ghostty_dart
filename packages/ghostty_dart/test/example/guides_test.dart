// The code blocks of the guides in doc/ come from example/guides
// (tool/check_excerpts.dart), so what they claim to print is checked here.
import 'dart:convert';
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:test/test.dart';

import '../../example/guides/drawing_the_screen.dart';
import '../../example/guides/encoding_input.dart';
import '../../example/guides/selection_and_search.dart';
import '../../example/guides/state_and_memory.dart';
import '../../example/guides/terminal_basics.dart';
import '../../example/guides/without_a_terminal.dart';
import '../support/load.dart';

void main() {
  setUpAll(loadForTest);

  VtTerminal terminalWith(String output) {
    final terminal = VtTerminal(cols: 20, rows: 4)..write(utf8.encode(output));
    addTearDown(terminal.dispose);
    return terminal;
  }

  test('terminal basics', () {
    expect(createTerminal, prints('build\n13\nHello, world!\n'));
    expect(
      answerTheProgram,
      prints('title: vim\nbell\n${utf8.encode('\x1b[1;1R')}\n'),
    );
    expect(scrollback, prints('67 of 101, 24 visible\n'));
    expect(readCells, prints('D\ntrue\nhttps://dart.dev\n'));
    expect(features, prints('$libghosttyVtVersion\n'));
  });

  test('state and memory', () async {
    final terminal = terminalWith('one\r\n' * 50);
    String textOf(VtTerminal t) => TerminalFormatter(t).formatText();

    final snapshot = save(terminal);
    final whole = restore(snapshot);
    addTearDown(whole.dispose);
    expect(textOf(whole), textOf(terminal));

    var firstScreen = '';
    final stepped = await restoreInSteps(
      snapshot,
      (t) => firstScreen = textOf(t),
    );
    addTearDown(stepped.dispose);
    expect(firstScreen, contains('one'));
    expect(textOf(stepped), textOf(terminal));

    var steps = 0;
    void step() => compressWhenIdle(terminal, () {
      if (++steps < 100) step();
    });
    step();
    expect(steps, lessThan(100));
    expect(() => memory(terminal), prints(matches(r'^[1-9]\d* KiB\n$')));
  });

  test('without a terminal', () {
    expect(widths, prints('5\n6\n2\n'));
    expect(colors, prints('RgbColor(30, 144, 255)\nnull\n'));
    expect(
      parsers,
      prints(allOf(contains('bold'), contains('196'), endsWith('(hello)\n'))),
    );
    expect(logs, returnsNormally);
  });

  test('drawing the screen', () {
    final terminal = terminalWith('a漢\x1b[7mb\x1b[0m');
    final canvas = _RecordingCanvas();
    final painter = ScreenPainter();
    addTearDown(painter.dispose);

    painter.paint(terminal, canvas);
    expect(canvas.calls, containsAllInOrder(['clear 0', '0,0 a漢', '3,0 b']));
    expect(canvas.calls.last, 'cursor 4,0');

    // It stays in its row, so no row is dirty.
    terminal.write(utf8.encode('\x1b[1;2H'));
    canvas.calls.clear();
    painter.paint(terminal, canvas);
    expect(canvas.calls, ['cursor 1,0']);

    canvas.calls.clear();
    painter.paint(terminal, canvas);
    expect(canvas.calls, isEmpty, reason: 'nothing changed');
  });

  test('encoding input', () {
    final sent = <String>[];
    void send(Uint8List bytes) => sent.add(utf8.decode(bytes));

    final terminal = terminalWith('\x1b[?1000h\x1b[?1006h\x1b[?1004h');
    encodeKeys(terminal, send);
    encodeMouse(terminal, send);
    reportFocus(terminal, send);
    expect(sent, ['\x1b[A', '\x03', '\x1b[<0;2;2M', '\x1b[I']);
  });

  test('a paste with a newline needs the consent of the user', () {
    final pasted = BytesBuilder();
    final terminal = terminalWith('')..onWritePty = pasted.add;

    paste(terminal, (_) => false);
    expect(pasted.takeBytes(), isEmpty);
    paste(terminal, (_) => true);
    expect(utf8.decode(pasted.takeBytes()), startsWith('ls'));
  });

  test('selection and search', () {
    expect(selectAndCopy, prints('file\n'));

    final terminal = terminalWith('error one\r\nerror two');
    expect(() => searchText(terminal), prints('2 matches\n'));
    expect(() => exportScreen(terminal), prints(isNot('0\n')));
    expect(
      () => followACell(terminal),
      prints('${const GridPoint.screen(0, 0)}\n'),
    );

    final search = TerminalSearch(terminal, needle: 'error');
    addTearDown(search.dispose);
    var steps = 0;
    void step() => searchInSteps(search, () {
      if (++steps < 100) step();
    });
    step();
    expect(search.status, SearchStatus.complete);
  });
}

class _RecordingCanvas implements Canvas {
  final calls = <String>[];

  @override
  void clearRow(int y) => calls.add('clear $y');

  @override
  void drawText(
    int x,
    int y,
    String text,
    RgbColor color,
    RgbColor background,
  ) {
    if (text.trim().isNotEmpty) calls.add('$x,$y ${text.trim()}');
  }

  @override
  void moveCursor(RenderCursor cursor) =>
      calls.add('cursor ${cursor.position?.x},${cursor.position?.y}');
}
