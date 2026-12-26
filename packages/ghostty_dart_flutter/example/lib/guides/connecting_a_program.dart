// The code of doc/connecting_a_program.md.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

// #region program
/// The program behind a terminal: a pty, an SSH channel, a socket...
abstract interface class Program {
  Stream<Uint8List> get output;
  void write(Uint8List bytes);
  void resize(int columns, int rows);
  void close();
}
// #endregion program

class ProgramView extends StatefulWidget {
  const ProgramView({super.key, required this.program});

  final Program program;

  @override
  State<ProgramView> createState() => ProgramViewState();
}

// #region connect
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
// #endregion connect

VtTerminalController secondClient(Program session) {
  // #region reply
  final mirror = VtTerminalController(
    onOutput: session.write, // what this user types
    onReply: (_) {}, // the first terminal already answers the program
  );
  // #endregion reply
  return mirror;
}
