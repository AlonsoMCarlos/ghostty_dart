On the web the terminal is the official WebAssembly build of libghostty-vt. The
API is the same; the difference is that a browser can only load a module
asynchronously, so your app has to wait for it before it uses anything else.

In a Flutter app, call `ensureVtInitialized()` of
[`ghostty_dart_flutter`](https://pub.dev/packages/ghostty_dart_flutter) and skip
the rest of this guide: the module travels with the app.

## Load the module

<?code-excerpt "example/guides/web.dart (main)"?>
```dart
Future<void> main() async {
  await loadVtLibrary(url: Uri.parse('ghostty-vt.wasm'));

  final terminal = VtTerminal(cols: 80, rows: 24);
  terminal.write(utf8.encode('Hello from the browser'));
  print(TerminalFormatter(terminal).formatText());
  terminal.dispose();
}
```

The package ships the module it was built for, as
`package:ghostty_dart/assets/ghostty-vt.wasm`. Copy it next to your page, and
again whenever you upgrade the package. If you already have its bytes, pass them
as `bytes:` instead of the `url:`.

On the other platforms the same call only checks the version of the library, so
one `main` works everywhere.

## Compile

Both compilers of Dart work: JavaScript (`dart compile js`) and WebAssembly
(`dart compile wasm`).

## What is missing

- **Images** of the Kitty graphics protocol: libghostty-vt leaves them out of
  its WebAssembly build.
- **`useVtStderrLogging`**: a browser has no standard error. Use
  `setVtLogHandler`.
