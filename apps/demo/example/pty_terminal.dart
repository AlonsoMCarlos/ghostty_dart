// The shell of ghostty_dart_flutter's doc/connecting_a_program.md. Run it with
// `flutter run -t example/pty_terminal.dart`.
import 'dart:async';
import 'dart:io';

import 'package:flutter_pty2/flutter_pty2.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const MaterialApp(home: Scaffold(body: ShellTerminal())));

class ShellTerminal extends StatefulWidget {
  const ShellTerminal({super.key});

  @override
  State<ShellTerminal> createState() => ShellTerminalState();
}

// #region pty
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
// #endregion pty
