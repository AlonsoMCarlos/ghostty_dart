// Shared by the effects tests.

import 'package:ghostty_dart/ghostty_dart.dart';

/// Every callback setter, installed with a no-op.
void setEveryCallback(VtTerminal terminal) {
  terminal
    ..onWritePty = (_) {}
    ..onBell = () {}
    ..onEnquiry = (() => 'x')
    ..onXtversion = (() => 'x')
    ..onTitleChanged = (_) {}
    ..onPwdChanged = (_) {}
    ..onSizeQuery = (() => null)
    ..onColorSchemeQuery = (() => null)
    ..onDeviceAttributesQuery = (() => null)
    ..onClipboardWrite = ((_) => null)
    ..onClipboardRead = ((_) => null)
    ..onDesktopNotification = (_) {}
    ..onProgressReport = (_) {}
    ..onProgramStatus = (_) {}
    ..onSemanticPrompt = (_) {}
    ..onReset = () {}
    ..onResizeWindow = (_) {}
    ..onRenderHold = (_) {}
    ..onUnknownSequence = (_) {};
}
