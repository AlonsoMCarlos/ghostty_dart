The defaults suit an app with a few terminals: only what changes is drawn again. This guide explains the options for the other cases. The numbers behind
them are in the
[benchmarks](https://github.com/AlonsoMCarlos/ghostty_dart/blob/main/benchmarks/README.md).

Measure in profile mode (`flutter run --profile`). In debug mode Dart is several
times slower and says nothing about your app.

<?code-excerpt "example/lib/guides/performance.dart (options)"?>
```dart
VtTerminalView(
  controller: controller,
  floodPacing: VtFloodPacing.balanced,
  cacheBudget: 4 * 1024 * 1024,
)
```

## Fast output

When a program prints faster than anyone can read, the view paints at most about
60 times a second, on any display. `floodPacing: VtFloodPacing.balanced` makes it
about 30, for a phone or for many terminals at once. Typing and full-screen
programs are not affected: they always paint on the next frame.

## Memory of a view

To draw faster, a view keeps the rows and the glyphs it has drawn: 16 MiB at
most, which is the `cacheBudget`. Lower it for many small views. Raise it only if
your app switches between many full screens of text. The view frees that memory by
itself when it is hidden or when the system is short of it.

## Memory of a terminal

The scrollback belongs to the controller, which keeps up to 10 MiB of it:

<?code-excerpt "example/lib/guides/performance.dart (scrollback)"?>
```dart
final controller = VtTerminalController(
  scrollbackMaxBytes: 50 * 1024 * 1024,
  scrollbackMaxLines: 100000, // the first limit reached applies
);
```

Dispose the controllers of closed tabs. That memory is not Dart's, so the garbage
collector does not know how much there is.

## Text rendering

`textRendering` chooses how text is drawn. The default, `VtTextRendering.atlas`,
draws each glyph once and copies it. `VtTextRendering.paragraphs` lays out every
row with Flutter's text engine. It is slower; use it if your font changes its
glyphs depending on their neighbours, or to find out whether something odd comes
from the atlas.

## In your own code

- **Pass bytes on.** `writeBytes` with what the pty gave you, without turning it
  into a `String`.
- **Keep listeners cheap.** The controller notifies on every write. Rebuild a
  small widget, not the whole page.
- **Do not rebuild the view** for each change of the terminal. It repaints by
  itself.
