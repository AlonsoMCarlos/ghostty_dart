// The SSH code of ghostty_dart_flutter's doc/connecting_a_program.md. It is
// here for the fakes, which have the API of package:dartssh2.
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

import '../xterm_examples/fakes.dart';

// #region ssh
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
// #endregion ssh
