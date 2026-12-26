// The code of doc/touch_mouse_and_scrolling.md.
import 'package:flutter/gestures.dart';
import 'package:ghostty_dart/ghostty_dart.dart';
import 'package:ghostty_dart_flutter/ghostty_dart_flutter.dart';
import 'package:material_ui/material_ui.dart';

Widget links(VtTerminalController controller, void Function(Uri) openLink) =>
    // #region links
    VtTerminalView(
      controller: controller,
      onTapUp: (details, cell) {
        final link = controller.terminal.gridRef(cell)?.hyperlinkUri;
        final uri = link == null ? null : Uri.tryParse(link);
        if (uri != null && uri.isScheme('https')) openLink(uri);
      },
    )
// #endregion links
;

Widget contextMenu(BuildContext context, VtTerminalController controller) =>
    // #region menu
    VtTerminalView(
      controller: controller,
      onSecondaryTapDown: (details, cell) => showMenu<void>(
        context: context,
        position: RelativeRect.fromSize(
          details.globalPosition & Size.zero,
          MediaQuery.sizeOf(context),
        ),
        items: [
          PopupMenuItem(
            onTap: controller.selectAll,
            child: const Text('Select all'),
          ),
          PopupMenuItem(
            onTap: controller.clearSelection,
            child: const Text('Clear selection'),
          ),
        ],
      ),
    )
// #endregion menu
;

Widget selectOnly(VtTerminalController controller) =>
    // #region mouse-filter
    VtTerminalView(
      controller: controller,
      // The program gets the wheel, but clicks and drags always select.
      mouseReportFilter: (event) => switch (event.button) {
        MouseButton.four || MouseButton.five => true,
        _ => false,
      },
    )
// #endregion mouse-filter
;

Widget touchOnlyHistory(
  VtTerminalController controller,
  void Function(int rows) scrollHistory,
) =>
    // #region scroll-hook
    VtTerminalView(
      controller: controller,
      onTerminalScroll: (event) {
        if (event.kind != PointerDeviceKind.touch) return false; // as usual
        scrollHistory(event.rows); // negative towards older output
        return true; // the terminal does not scroll
      },
    )
// #endregion scroll-hook
;

// #region scrollbar
class ScrollPosition extends StatelessWidget {
  const ScrollPosition({super.key, required this.controller});

  final VtTerminalController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final bar = controller.scrollbar;
      final below = bar.total - bar.length - bar.offset;
      if (below <= 0) return const SizedBox.shrink();
      return TextButton(
        onPressed: () =>
            controller.scrollViewport(const ViewportScroll.bottom()),
        child: Text('$below lines below'),
      );
    },
  );
}
// #endregion scrollbar
