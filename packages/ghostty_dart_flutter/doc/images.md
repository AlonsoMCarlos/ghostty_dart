Programs can show images in the terminal with the
[Kitty graphics protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/):
`kitten icat`, `timg` and the previews of many file managers do. The view draws
them, animations included, on every platform except the web.

## Decode PNG

Most tools send PNG, which has to be decoded by your app. The package has a
decoder; install it once, when the app starts:

<?code-excerpt "example/lib/guides/images.dart (decoder)"?>
```dart
import 'package:ghostty_dart/ghostty_dart.dart' show setVtPngDecoder;
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

void main() {
  setVtPngDecoder(decodeVtPng);
  runApp(const MyApp());
}
```

It is not installed by itself because it is shared by every terminal of the
process, and an app may want its own.

## Tell the program the size in pixels

Tools scale an image to the window, so they ask the pty how many pixels it has.
Forward `pixelWidth` and `pixelHeight` of `onResize` if your pty package can set
them.

## Memory

Each screen of a terminal keeps up to 10 MB of images. `imageStorageLimit` sets
another limit, or turns the images off:

<?code-excerpt "example/lib/guides/images.dart (limit)"?>
```dart
final controller = VtTerminalController(
  imageStorageLimit: 0, // no images; programs fall back to text
);
```
