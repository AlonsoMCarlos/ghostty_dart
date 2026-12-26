A controller moves bytes. The output of the program goes in with `writeBytes`,
and `onOutput` gives you what the program should read: keys, pastes, mouse
reports and the answers to its questions. `onResize` tells you the new size, for
the program to adapt.

## Any program

Suppose your app describes a program like this:

<?code-excerpt "example/lib/guides/connecting_a_program.dart (program)"?>
```dart
/// The program behind a terminal: a pty, an SSH channel, a socket...
abstract interface class Program {
  Stream<Uint8List> get output;
  void write(Uint8List bytes);
  void resize(int columns, int rows);
  void close();
}
```

Then this widget is all it takes to connect one:

<?code-excerpt "example/lib/guides/connecting_a_program.dart (connect)"?>
```dart
class ProgramViewState extends State<ProgramView> {
  late final controller = VtTerminalController(
    onOutput: widget.program.write,
    onResize: (columns, rows, _, _) => widget.program.resize(columns, rows),
  );
  late final StreamSubscription<void> _output;

  @override
  void initState() {
    super.initState();
    _output = widget.program.output.listen(
      controller.writeBytes,
      onDone: () => controller.write('\r\n[the program has ended]\r\n'),
    );
  }

  @override
  void dispose() {
    unawaited(_output.cancel());
    widget.program.close();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VtTerminalView(controller: controller, autofocus: true);
}
```

Pass the bytes on as they come. Decoding them first is slower and breaks the
characters that arrive in two pieces.

The view fits the terminal to its own size, and calls `onResize` after the frame
in which it changed. Start the program after the first frame if you want it to
know its real size from the beginning.

## A local shell

A shell needs a pseudoterminal, or pty, which Flutter does not have. This package
does not depend on any pty package, so choose one.
[`flutter_pty2`](https://pub.dev/packages/flutter_pty2) works on Linux, macOS and
Windows. It compiles C code on your machine, so it needs clang, Xcode or Visual
Studio.

<?code-excerpt "../../apps/demo/example/pty_terminal.dart (pty)"?>
```dart
class ShellTerminalState extends State<ShellTerminal> {
  PtySession? _shell;

  late final controller = VtTerminalController(
    onOutput: (bytes) => _shell?.input.write(bytes),
    onResize: (columns, rows, _, _) =>
        _shell?.resize(PtySize(columns: columns, rows: rows)),
  );

  @override
  void initState() {
    super.initState();
    // Start the shell once the view has given the terminal its size.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  Future<void> _start() async {
    final shell = await Pty.spawn(
      PtySpawnOptions(
        executable: Platform.isWindows
            ? 'cmd.exe'
            : Platform.environment['SHELL'] ?? '/bin/sh',
        environment: const PtyEnvironment.inherit(
          overrides: {'TERM': 'xterm-256color', 'COLORTERM': 'truecolor'},
        ),
        size: PtySize(columns: controller.cols, rows: controller.rows),
      ),
    );
    if (!mounted) return shell.close();
    _shell = shell;
    shell.output.listen(controller.writeBytes);

    await shell.done; // it has ended, and all its output is here
    _shell = null;
    await shell.close();
    if (mounted) controller.write('\r\n[the shell has ended]\r\n');
  }

  @override
  void dispose() {
    unawaited(_shell?.close());
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VtTerminalView(controller: controller, autofocus: true);
}
```

Set `TERM` to `xterm-256color`, so that programs know which features they can
use.

The [demo app](https://github.com/AlonsoMCarlos/ghostty_dart/tree/main/apps/demo)
goes further: it limits what it queues for a program that does not read, and
hangs up the shell as closing a window does, so that it can save its history.

## SSH

With [`dartssh2`](https://pub.dev/packages/dartssh2) and a connected client:

<?code-excerpt "../ghostty_dart_xterm/test/migration/guides/ssh_terminal.dart (ssh)"?>
```dart
Future<void> openShell(
  SSHClient client,
  VtTerminalController controller,
) async {
  final session = await client.shell(
    pty: SSHPtyConfig(width: controller.cols, height: controller.rows),
  );
  controller
    ..onOutput = session.write
    ..onResize = session.resizeTerminal;
  session.stdout.listen(controller.writeBytes);
  session.stderr.listen(controller.writeBytes);
}
```

## Several views of one program

When two terminals show the same session, both understand the questions of the
program, but only one should answer. Give the others an `onReply` that drops the
answers:

<?code-excerpt "example/lib/guides/connecting_a_program.dart (reply)"?>
```dart
final mirror = VtTerminalController(
  onOutput: session.write, // what this user types
  onReply: (_) {}, // the first terminal already answers the program
);
```

## What the program tells your app

`onTitleChanged` gives the title of the window, and `onBell` runs when the
program rings the bell. For the rest, such as the working directory,
notifications or progress, set the callbacks of `controller.terminal`: see
[Terminal basics](https://pub.dev/documentation/ghostty_dart/latest/topics/terminal-basics-topic.html).
The controller itself uses `onWritePty`, `onBell`, `onTitleChanged` and
`onRenderHold`, so leave those four alone.

Write to the terminal only through the controller. With
`controller.terminal.write` the view would not know that something changed.
