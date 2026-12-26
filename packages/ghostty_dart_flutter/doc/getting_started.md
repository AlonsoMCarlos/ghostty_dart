`ghostty_dart_flutter` has two main parts. A
[`VtTerminalController`](https://pub.dev/documentation/ghostty_dart_flutter/latest/ghostty_dart_flutter/VtTerminalController-class.html)
is the terminal: it takes the output of a program and gives you what the user
types. A
[`VtTerminalView`](https://pub.dev/documentation/ghostty_dart_flutter/latest/ghostty_dart_flutter/VtTerminalView-class.html)
is the widget that shows it. Which program is behind it, a shell, an SSH
connection or your own code, is up to your app.

## Install

```sh
flutter pub add ghostty_dart_flutter
```

On its first build your app downloads the native library for its platform and
checks it against a hash in the package. There is no compiler to install. To use
a mirror or a library of your own, see the
[build hook options](https://pub.dev/documentation/ghostty_dart/latest/topics/build-hook-options-topic.html).

Android needs `minSdk` 24 or higher, iOS 14 and macOS 13.

## Add a font

Flutter has no monospace font that exists on every platform, so ship one with
your app and declare it in `pubspec.yaml`:

```yaml
flutter:
  fonts:
    - family: JetBrains Mono
      fonts:
        - asset: fonts/JetBrainsMono-Regular.ttf
        - asset: fonts/JetBrainsMono-Bold.ttf
          weight: 700
```

Without a font the view asks the platform for one by name. That works on most
desktops, but not on the web, where Flutter cannot use the fonts of the machine.

## Show a terminal

This is a whole app. Instead of a program it has an echo: what you type comes
back as output. Like the rest of the guides it uses `material_ui`, the Material
package since Flutter 3.50 (`flutter pub add material_ui`).

<?code-excerpt "example/lib/guides/getting_started.dart (app)"?>
```dart
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

Future<void> main() async {
  await ensureVtInitialized(); // needed on the web, harmless elsewhere
  runApp(const MaterialApp(home: TerminalScreen()));
}

class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  late final VtTerminalController _controller;

  @override
  void initState() {
    super.initState();
    _controller = VtTerminalController(
      onOutput: (bytes) => _controller.writeBytes(bytes), // echo the keys
    );
    _controller.write('Hello, \x1b[1;32mterminal\x1b[0m!\r\n');
  }

  @override
  void dispose() {
    _controller.dispose(); // the view never does
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: VtTerminalView(
        controller: _controller,
        autofocus: true,
        textStyle: const TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14),
      ),
    ),
  );
}
```

Three things to remember from it:

- **Load the library first.** A browser can only load it asynchronously, so an
  app that runs on the web has to await `ensureVtInitialized()` before it
  creates a controller.
- **Create the controller once**, in `initState` or higher up, never in `build`.
- **Dispose it yourself.** The view does not, so that a terminal can outlive its
  view. One controller is shown by one view at a time.

## Next steps

- [Connect a program](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/connecting-a-program-topic.html):
  a local shell, SSH or anything with bytes in and out.
- [Appearance](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/appearance-topic.html):
  fonts, colours, the cursor and accessibility.
- [Keyboard and text input](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/keyboard-and-text-input-topic.html),
  for phones too.

If your app uses `package:xterm`, start with
[`ghostty_dart_xterm`](https://pub.dev/packages/ghostty_dart_xterm) instead: it
has the same API on top of this package.

## If something looks wrong

| What you see | Why |
|---|---|
| Columns do not line up | The font is not monospaced, or it was not found. Check the family name in `pubspec.yaml` |
| Lines wrap at the wrong column | The program does not know its size. Forward `onResize` to it |
| An error about unbounded constraints | The view fills its parent, so give it a size: an `Expanded` in a `Column`, for example |
| Nothing works on the web | `ensureVtInitialized()` was not awaited before the first controller |
| A paste does nothing | It has several lines, and those need your consent: see [Selection and clipboard](https://pub.dev/documentation/ghostty_dart_flutter/latest/topics/selection-and-clipboard-topic.html) |
