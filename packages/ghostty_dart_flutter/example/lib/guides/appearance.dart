// The code of doc/appearance.md.
import 'package:flutter/widgets.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';

Widget font(VtTerminalController controller) =>
    // #region font
    VtTerminalView(
      controller: controller,
      textStyle: const TextStyle(
        fontFamily: 'JetBrains Mono',
        fontSize: 14,
        height: 1.2, // the line height
      ),
      padding: const EdgeInsets.all(8),
    )
// #endregion font
;

// #region theme
const nord = VtTerminalTheme(
  cursor: Color(0xFFD8DEE9),
  selection: Color(0xFF434C5E),
  foreground: Color(0xFFD8DEE9),
  background: Color(0xFF2E3440),
  black: Color(0xFF3B4252),
  red: Color(0xFFBF616A),
  green: Color(0xFFA3BE8C),
  yellow: Color(0xFFEBCB8B),
  blue: Color(0xFF81A1C1),
  magenta: Color(0xFFB48EAD),
  cyan: Color(0xFF88C0D0),
  white: Color(0xFFE5E9F0),
  brightBlack: Color(0xFF4C566A),
  brightRed: Color(0xFFBF616A),
  brightGreen: Color(0xFFA3BE8C),
  brightYellow: Color(0xFFEBCB8B),
  brightBlue: Color(0xFF81A1C1),
  brightMagenta: Color(0xFFB48EAD),
  brightCyan: Color(0xFF8FBCBB),
  brightWhite: Color(0xFFECEFF4),
  searchHitBackground: Color(0xFFEBCB8B),
  searchHitBackgroundCurrent: Color(0xFFD08770),
  searchHitForeground: Color(0xFF2E3440),
);

final controller = VtTerminalController(theme: nord);
// #endregion theme

void changeTheme() {
  // #region change-theme
  controller.theme = VtTerminalTheme.defaultTheme;
  // #endregion change-theme
}

Widget cursor(VtTerminalController controller) =>
    // #region cursor
    VtTerminalView(
      controller: controller,
      cursorStyle: VtCursorStyle.bar,
      cursorBlink: false,
      cursorGlide: true,
      barCursorThicknessFraction: 1 / 6,
    )
// #endregion cursor
;

Widget translucent(VtTerminalController controller) =>
    // #region translucent
    DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF1D3557), Color(0xFF457B9D)],
        ),
      ),
      child: VtTerminalView(controller: controller, backgroundOpacity: 0.8),
    )
// #endregion translucent
;

// #region zoom
class ZoomableTerminal extends StatefulWidget {
  const ZoomableTerminal({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  State<ZoomableTerminal> createState() => _ZoomableTerminalState();
}

class _ZoomableTerminalState extends State<ZoomableTerminal> {
  final _transform = TransformationController();
  var _zoom = 1.0;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _transform,
    onInteractionEnd: (_) =>
        setState(() => _zoom = _transform.value.getMaxScaleOnAxis()),
    child: VtTerminalView(controller: widget.controller, zoom: _zoom),
  );
}
// #endregion zoom
