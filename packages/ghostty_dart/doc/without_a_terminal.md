Some parts of the library are useful on their own, and give the same answers as
the terminal.

## The width of a text

How many cells a text takes, to align columns or cut a line:

<?code-excerpt "example/guides/without_a_terminal.dart (width)"?>
```dart
print(textCellWidth('hello')); // 5
print(textCellWidth('日本語')); // 6
print(textCellWidth('👍🏽')); // 2
```

`'日本語'.length` is 3 and `'👍🏽'.length` is 4, so the length of a `String` is not
its width.

## Colours

Names of X11 colours and the usual notations:

<?code-excerpt "example/guides/without_a_terminal.dart (color)"?>
```dart
print(parseColor('#1e90ff')); // RgbColor(30, 144, 255)
print(tryParseColor('no such colour')); // null
```

## Escape sequences

`SgrParser` reads the numbers of a style (`ESC [ … m`), and `OscParser` the
commands that programs send to the terminal, such as a new title:

<?code-excerpt "example/guides/without_a_terminal.dart (parsers)"?>
```dart
final sgr = SgrParser();
for (final attribute in sgr.parseString('1;38;5;196')) {
  print(attribute); // bold, then a foreground from the palette
}
sgr.dispose();

final osc = OscParser();
final command = osc.parse(utf8.encode('2;hello')); // the title "hello"
osc.dispose();
```

To answer a program without a terminal, for example in a test, use
`encodeSizeReport`, `encodeModeReport` and `encodeColorSchemeReport`.

## Messages of the library

What the library logs is discarded by default. To see it while you develop:

<?code-excerpt "example/guides/without_a_terminal.dart (logs)"?>
```dart
setVtLogHandler(
  (level, scope, message) => print('${level.name} $scope: $message'),
);
```
