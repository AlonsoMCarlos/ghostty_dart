import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_xterm/core.dart';

void main() {
  late Terminal terminal;
  setUp(() => terminal = Terminal());
  tearDown(() => terminal.dispose());

  BufferLine line(int y) => terminal.buffer.lines[y];

  test('each kind of underline has its bit, and all of them underline', () {
    terminal.write(
      '\x1b[4ma\x1b[4:2mb\x1b[4:3mc\x1b[4:4md\x1b[4:5me\x1b[0;53mf',
    );

    const underline = CellAttr.underline;
    expect(
      [for (var x = 0; x < 6; x++) line(0).getAttributes(x)],
      [
        underline,
        underline | CellAttr.doubleUnderline,
        underline | CellAttr.undercurl,
        underline | CellAttr.dottedUnderline,
        underline | CellAttr.dashedUnderline,
        CellAttr.overline,
      ],
    );
  });

  test('the colour of the underline', () {
    terminal.write('\x1b[4;58:2::1:2:3ma\x1b[58:5:99mb\x1b[59mc');

    expect(line(0).getUnderlineColor(0), CellColor.rgb | 0x010203);
    expect(line(0).getUnderlineColor(1), CellColor.palette | 99);
    expect(line(0).getUnderlineColor(2), 0);
    final cell = CellData.empty();
    line(0).getCellData(1, cell);
    expect(cell.underlineColor, CellColor.palette | 99);
  });

  test('the marks after the first character of a cell', () {
    terminal.write('ae\u0301x');

    expect(line(0).hasCombiningCharacters, isTrue);
    expect(line(0).getCombiningCharacters(0), isNull);
    expect(line(0).getCombiningCharacters(1), '\u0301');
    expect(line(1).hasCombiningCharacters, isFalse);
  });

  test('protected cells', () {
    terminal.write('a\x1b[1"qb\x1b[0"qc');

    expect(
      [for (var x = 0; x < 3; x++) line(0).isProtected(x)],
      [false, true, false],
    );
  });

  test('prompt, input and output', () {
    terminal.write('\x1b]133;A\x07\$ \x1b]133;B\x07ls\r\n\x1b]133;C\x07out');

    expect(line(0).getSemanticContent(0), CellAttr.semanticPrompt);
    expect(line(0).getSemanticContent(2), CellAttr.semanticInput);
    expect(line(1).getSemanticContent(0), 0);
  });

  test('changing a cell drops what the engine said of the line', () {
    terminal.write('e\u0301');
    final snapshot = line(0)..setCodePoint(0, 0x41);

    expect(snapshot.getCombiningCharacters(0), isNull);
  });

  test('a cursor style has one kind of underline', () {
    final style = CursorStyle()
      ..setUndercurl()
      ..setDashedUnderline();
    expect(style.isUnderline, isTrue);
    expect(style.isUndercurl, isFalse);
    expect(style.isDashedUnderline, isTrue);

    style.setUnderline();
    expect(style.attrs, CellAttr.underline);
    style
      ..setDoubleUnderline()
      ..unsetUnderline();
    expect(style.attrs, 0);
  });

  test('the cursor has the colour of the underline', () {
    terminal.write('\x1b[4:3;58:5:99m');

    expect(terminal.cursor.isUndercurl, isTrue);
    expect(terminal.cursor.underlineColor, CellColor.palette | 99);
  });

  test('the boundary of a line goes over its rows', () {
    terminal
      ..resize(6, 5)
      ..write('  ab cdef  \r\nnext\r\n\r\n中文');

    BufferRangeLine range(int x1, int y1, int x2, int y2) =>
        BufferRangeLine(CellOffset(x1, y1), CellOffset(x2, y2));
    final buffer = terminal.buffer;
    expect(buffer.getLineBoundary(const CellOffset(5, 1)), range(2, 0, 3, 1));
    expect(buffer.getLineBoundary(const CellOffset(0, 2)), range(0, 2, 4, 2));
    expect(buffer.getLineBoundary(const CellOffset(0, 3)), range(0, 3, 6, 3));
    expect(buffer.getLineBoundary(const CellOffset(0, 4)), range(0, 4, 4, 4));
    expect(buffer.getLineBoundary(const CellOffset(0, 5)), isNull);
  });
}
