// The code of doc/getting_started.md.
// #region app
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
// #endregion app
