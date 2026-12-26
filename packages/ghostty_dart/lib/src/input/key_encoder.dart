/// The key encoder (`key/encoder.h`): turns [VtKeyEvent]s into the bytes a
/// program expects, in legacy, Kitty keyboard protocol or win32-input-mode
/// encoding.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../core/internal.dart';
import '../core/library_info.dart' show libghosttyVtVersion;
import '../core/mode.dart' show TerminalMode;
import '../ffi/bindings.dart';
import '../ffi/ffi.dart';
import '../terminal/terminal.dart';
import 'encode_buffer.dart';
import 'key.dart';

/// Encodes key events into terminal input bytes (`GhosttyKeyEncoder`),
/// following the terminal's keyboard modes.
///
/// Sync it with the terminal before encoding, because programs change the
/// modes it depends on (application cursor keys, Kitty flags, ...):
///
/// ```dart
/// final encoder = KeyEncoder();
/// encoder.setFromTerminal(terminal);
/// final bytes = encoder.encode(
///   const VtKeyEvent(key: VtKey.arrowUp),
/// ); // ESC [ A, or ESC O A in application cursor mode
/// pty.write(bytes);
/// encoder.dispose();
/// ```
///
/// ## Ownership
///
/// The encoder owns a native encoder, a native key event that it reuses for
/// every [encode], and a reusable output buffer, so encoding allocates no
/// native memory. Call [dispose] when done; a finalizer frees everything if
/// you forget. After [dispose], every member except [isDisposed] and
/// [dispose] throws [StateError]. The encoder does not keep a reference to
/// any terminal.
///
/// {@category encoding-input}
final class KeyEncoder implements Finalizable {
  /// Creates an encoder with default options: legacy encoding, every mode
  /// off.
  ///
  /// Throws [GhosttyException] if the library fails to allocate it and
  /// [IncompatibleLibraryException] if the loaded libghostty-vt is not a
  /// supported 1.x version.
  KeyEncoder() : _handle = _createEncoder() {
    try {
      _event = _createEvent();
    } catch (_) {
      _handle.dispose();
      rethrow;
    }
    bindHandle(this, _handle);
    _handle
      ..addCleanup(_event.dispose)
      ..addCleanup(_output.dispose)
      ..addCleanup(_text.dispose);
  }

  static final _encoderFinalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(GhosttyKeyEncoder)>>(
      ghostty_key_encoder_free,
    ).cast(),
  );

  static final _eventFinalizer = NativeFinalizer(
    Native.addressOf<NativeFunction<Void Function(GhosttyKeyEvent)>>(
      ghostty_key_event_free,
    ).cast(),
  );

  static NativeHandle<GhosttyKeyEncoderImpl> _createEncoder() => NativeHandle(
    createNative<GhosttyKeyEncoderImpl>(
      'ghostty_key_encoder_new',
      (out) => ghostty_key_encoder_new(nullptr, out),
    ),
    typeName: 'KeyEncoder',
    free: (p) => ghostty_key_encoder_free(p),
    finalizer: _encoderFinalizer,
  );

  static NativeHandle<GhosttyKeyEventImpl> _createEvent() => NativeHandle(
    createNative<GhosttyKeyEventImpl>(
      'ghostty_key_event_new',
      (out) => ghostty_key_event_new(nullptr, out),
    ),
    typeName: 'KeyEncoder',
    free: (p) => ghostty_key_event_free(p),
    finalizer: _eventFinalizer,
  );

  final NativeHandle<GhosttyKeyEncoderImpl> _handle;
  late final NativeHandle<GhosttyKeyEventImpl> _event;
  final EncodeBuffer _output = EncodeBuffer();

  /// Holds the UTF-8 text of the native event: `ghostty_key_event_set_utf8`
  /// does not copy, so the bytes must stay valid until the text is set
  /// again or the event is freed.
  final GrowableNativeBuffer _text = GrowableNativeBuffer(32);

  /// The event last copied into the native event, so [encode] only calls
  /// the setters for fields that changed. `null` until the first [encode].
  VtKeyEvent? _applied;

  /// The Windows key data the native event holds. Kept apart from [_applied]
  /// so that its setter, which libghostty-vt before 1.1.0 does not have, is
  /// only called once an event carries such data.
  Win32KeyData _appliedWin32 = Win32KeyData.none;

  /// Whether [configure] has set `win32Input`, which libghostty-vt before
  /// 1.1.0 does not know, not even to reset it.
  bool _win32InputSet = false;

  /// Whether [dispose] has been called.
  bool get isDisposed => _handle.isDisposed;

  /// Sets encoder options.
  ///
  /// Only the arguments you pass change; the others keep their current values.
  ///
  /// - [cursorKeyApplication]: DEC mode 1, application cursor keys.
  /// - [keypadKeyApplication]: DEC mode 66, application keypad.
  /// - [ignoreKeypadWithNumLock]: DEC mode 1035.
  /// - [altEscPrefix]: DEC mode 1036, Alt sends an ESC prefix.
  /// - [modifyOtherKeysState2]: xterm `modifyOtherKeys` mode 2.
  /// - [kittyFlags]: the Kitty keyboard protocol flags
  ///   ([KittyKeyboardFlags.disabled] for legacy encoding).
  /// - [macosOptionAsAlt]: whether macOS Option acts as Alt.
  /// - [backarrowKeyMode]: DEC mode 67; Backspace sends 0x08 instead of
  ///   0x7F.
  /// - [win32Input]: win32-input-mode, every press, repeat and release as a
  ///   Windows key record (`CSI Vk ; Sc ; Uc ; Kd ; Cs ; Rc _`). Kitty flags
  ///   win over it.
  ///
  /// Every option except [macosOptionAsAlt] and [win32Input] comes from the
  /// terminal; prefer [setFromTerminal] for those. Throws [ArgumentError] for
  /// [OptionAsAlt.unknown] and [UnsupportedError] for [win32Input] with
  /// libghostty-vt before 1.1.0 (both before changing anything).
  ///
  /// ## When to turn on win32Input
  ///
  /// It is for programs behind ConPTY, the Windows pseudoconsole, which
  /// turns the records back into full key events: Ctrl+Enter or a key
  /// release reach the program. The terminal cannot decide it for you.
  /// ConPTY sets [TerminalMode.win32Input] for every console, also for a
  /// program that asked the console for raw input
  /// (`ENABLE_VIRTUAL_TERMINAL_INPUT`) and is better served without it. The
  /// mode has to be on; the rest is your choice, for example:
  ///
  /// ```dart
  /// encoder
  ///   ..setFromTerminal(terminal) // turns win32Input off
  ///   ..configure(
  ///     win32Input:
  ///         terminal.isModeEnabled(TerminalMode.win32Input) &&
  ///         !terminal.isModifyOtherKeysState2,
  ///   );
  /// ```
  void configure({
    bool? cursorKeyApplication,
    bool? keypadKeyApplication,
    bool? ignoreKeypadWithNumLock,
    bool? altEscPrefix,
    bool? modifyOtherKeysState2,
    KittyKeyboardFlags? kittyFlags,
    OptionAsAlt? macosOptionAsAlt,
    bool? backarrowKeyMode,
    bool? win32Input,
  }) {
    final optionAsAlt = macosOptionAsAlt == null
        ? null
        : optionAsAltCodec.encode(macosOptionAsAlt);
    final encoder = _handle.pointer;
    withScratch(sizeOf<Int32>(), (memory) {
      void setBool(int option, bool? value) {
        if (value == null) return;
        memory.cast<Bool>().value = value;
        _set(encoder, option, memory.cast());
      }

      // First, because it is the only one that can fail.
      setBool(_Option.win32Input, win32Input);
      if (win32Input != null) _win32InputSet = true;
      setBool(_Option.cursorKeyApplication, cursorKeyApplication);
      setBool(_Option.keypadKeyApplication, keypadKeyApplication);
      setBool(_Option.ignoreKeypadWithNumLock, ignoreKeypadWithNumLock);
      setBool(_Option.altEscPrefix, altEscPrefix);
      setBool(_Option.modifyOtherKeysState2, modifyOtherKeysState2);
      setBool(_Option.backarrowKeyMode, backarrowKeyMode);
      if (kittyFlags != null) {
        memory.cast<Uint8>().value = kittyFlags.value;
        _set(encoder, _Option.kittyFlags, memory.cast());
      }
      if (optionAsAlt != null) {
        memory.cast<Int32>().value = optionAsAlt;
        _set(encoder, _Option.macosOptionAsAlt, memory.cast());
      }
    });
  }

  /// Puts every option back to its default, as on a new encoder: legacy
  /// encoding, every mode off, [OptionAsAlt.none].
  void resetOptions() {
    final encoder = _handle.pointer;
    for (final option in _Option.all) {
      _set(encoder, option, nullptr);
    }
    if (_win32InputSet) _set(encoder, _Option.win32Input, nullptr);
  }

  /// Copies the keyboard modes of [terminal] into the encoder: cursor key
  /// and keypad application modes, backarrow key mode,
  /// ignore-keypad-with-NumLock, Alt ESC prefix, `modifyOtherKeys` and the
  /// Kitty keyboard flags.
  ///
  /// Call it before encoding whenever the terminal may have received output
  /// since the last call. The terminal is read once; no reference to it is
  /// kept.
  ///
  /// The Option-as-Alt setting and win32-input-mode cannot come from the
  /// terminal: this resets them to [OptionAsAlt.none] and off, as the library
  /// does. Call [configure] with `macosOptionAsAlt` or `win32Input`
  /// afterwards if you use them.
  ///
  /// Throws [StateError] if either object is disposed.
  void setFromTerminal(VtTerminal terminal) {
    final terminalPointer = handleOf<GhosttyTerminalImpl>(terminal).pointer;
    checkResult(
      ghostty_key_encoder_set_from_terminal(_handle.pointer, terminalPointer),
      'ghostty_key_encoder_set_from_terminal',
    );
  }

  /// Encodes [event] with the current options and returns the bytes to send
  /// to the pty.
  ///
  /// Returns an empty list for events that produce no output, such as a
  /// lone modifier key in legacy mode or a release without Kitty
  /// [KittyKeyboardFlags.reportEvents].
  ///
  /// Throws [ArgumentError] for [VtKey.unknown] or [KeyAction.unknown],
  /// [RangeError] if [VtKeyEvent.unshiftedCodepoint] is not 0–0x10FFFF or a
  /// value of [VtKeyEvent.win32] is out of range, [UnsupportedError] if the
  /// event has [VtKeyEvent.win32] data and libghostty-vt is older than 1.1.0,
  /// and [StateError] after [dispose].
  Uint8List encode(VtKeyEvent event) {
    _apply(event);
    final encoder = _handle.pointer;
    final nativeEvent = _event.pointer;
    return _output.encode(
      'ghostty_key_encoder_encode',
      (buffer, capacity, written) => ghostty_key_encoder_encode(
        encoder,
        nativeEvent,
        buffer,
        capacity,
        written,
      ),
    );
  }

  /// Frees the encoder and its buffers.
  ///
  /// Safe to call more than once.
  void dispose() => _handle.dispose();

  /// Copies the fields of [event] that differ from [_applied] into the
  /// native event. Validates everything first, so a bad event leaves the
  /// native event unchanged.
  void _apply(VtKeyEvent event) {
    _handle.checkNotDisposed();
    final previous = _applied;
    if (previous == event) return;
    final key = vtKeyCodec.encode(event.key);
    final action = keyActionCodec.encode(event.action);
    RangeError.checkValueInInterval(
      event.unshiftedCodepoint,
      0,
      0x10FFFF,
      'unshiftedCodepoint',
    );
    final win32 = event.win32;
    if (win32 != _appliedWin32) _checkWin32(win32);
    final p = _event.pointer;
    // Forget the cache first: if a setter throws, the native event is
    // partly updated and the next encode must set every field again.
    _applied = null;
    if (previous?.key != event.key) {
      checkResult(
        ghostty_key_event_set_key(p, key),
        'ghostty_key_event_set_key',
      );
    }
    if (previous?.action != event.action) {
      checkResult(
        ghostty_key_event_set_action(p, action),
        'ghostty_key_event_set_action',
      );
    }
    if (previous?.modifiers != event.modifiers) {
      checkResult(
        ghostty_key_event_set_mods(p, keyModifiersToRaw(event.modifiers)),
        'ghostty_key_event_set_mods',
      );
    }
    if (previous?.consumedModifiers != event.consumedModifiers) {
      checkResult(
        ghostty_key_event_set_consumed_mods(
          p,
          keyModifiersToRaw(event.consumedModifiers),
        ),
        'ghostty_key_event_set_consumed_mods',
      );
    }
    if (previous?.isComposing != event.isComposing) {
      checkResult(
        ghostty_key_event_set_composing(p, event.isComposing),
        'ghostty_key_event_set_composing',
      );
    }
    if (previous?.unshiftedCodepoint != event.unshiftedCodepoint) {
      checkResult(
        ghostty_key_event_set_unshifted_codepoint(p, event.unshiftedCodepoint),
        'ghostty_key_event_set_unshifted_codepoint',
      );
    }
    if (previous?.text != event.text) _setText(p, event.text);
    if (win32 != _appliedWin32) _setWin32(p, win32);
    _applied = event;
  }

  static void _checkWin32(Win32KeyData data) {
    RangeError.checkValueInInterval(data.virtualKey, 0, 0xFF, 'virtualKey');
    RangeError.checkValueInInterval(data.scanCode, 0, 0xFF, 'scanCode');
    RangeError.checkValueInInterval(
      data.unicodeChar ?? 0,
      0,
      0xFFFF,
      'unicodeChar',
    );
    if (!_hasWin32KeyData) {
      throw UnsupportedError(
        'VtKeyEvent.win32 needs libghostty-vt 1.1.0 or later; '
        'the loaded library is $libghosttyVtVersion',
      );
    }
  }

  void _setWin32(Pointer<GhosttyKeyEventImpl> event, Win32KeyData data) {
    withScratch(sizeOf<GhosttyKeyEventWin32>(), (memory) {
      final raw = memory.cast<GhosttyKeyEventWin32>().ref
        ..virtual_key = data.virtualKey
        ..scan_code = data.scanCode
        ..extended = data.isExtended
        ..has_unicode_char = data.unicodeChar != null
        ..unicode_char = data.unicodeChar ?? 0;
      checkResult(
        ghostty_key_event_set_win32(event, raw),
        'ghostty_key_event_set_win32',
      );
    });
    _appliedWin32 = data;
  }

  void _setText(Pointer<GhosttyKeyEventImpl> event, String text) {
    final bytes = utf8.encode(text);
    _text.ensureCapacity(bytes.length);
    final data = _text.pointer;
    data.asTypedList(bytes.length).setAll(0, bytes);
    withScratch(sizeOf<GhosttyString>(), (memory) {
      final string = memory.cast<GhosttyString>().ref
        ..ptr = bytes.isEmpty ? nullptr : data
        ..len = bytes.length;
      checkResult(
        ghostty_key_event_set_utf8(event, string),
        'ghostty_key_event_set_utf8',
      );
    });
  }

  static void _set(
    Pointer<GhosttyKeyEncoderImpl> encoder,
    int option,
    Pointer<Void> value,
  ) => checkResult(
    ghostty_key_encoder_set(encoder, option, value),
    'ghostty_key_encoder_set',
  );
}

/// Whether the loaded library exports `ghostty_key_event_set_win32`, added in
/// 1.1.0. Asks for the symbol rather than comparing versions, which says
/// nothing certain about development builds.
final bool _hasWin32KeyData = () {
  try {
    Native.addressOf<
      NativeFunction<Int Function(GhosttyKeyEvent, GhosttyKeyEventWin32)>
    >(ghostty_key_event_set_win32);
    return true;
  } on ArgumentError {
    return false;
  }
}();

/// `GhosttyKeyEncoderOption` values.
abstract final class _Option {
  static const cursorKeyApplication =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_CURSOR_KEY_APPLICATION;
  static const keypadKeyApplication =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_KEYPAD_KEY_APPLICATION;
  static const ignoreKeypadWithNumLock = GhosttyKeyEncoderOption
      .GHOSTTY_KEY_ENCODER_OPT_IGNORE_KEYPAD_WITH_NUMLOCK;
  static const altEscPrefix =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_ALT_ESC_PREFIX;
  static const modifyOtherKeysState2 =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_MODIFY_OTHER_KEYS_STATE_2;
  static const kittyFlags =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_KITTY_FLAGS;
  static const macosOptionAsAlt =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT;
  static const backarrowKeyMode =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_BACKARROW_KEY_MODE;
  static const win32Input =
      GhosttyKeyEncoderOption.GHOSTTY_KEY_ENCODER_OPT_WIN32_INPUT;

  /// The options every supported libghostty-vt knows: all but [win32Input].
  static const all = [
    cursorKeyApplication,
    keypadKeyApplication,
    ignoreKeypadWithNumLock,
    altEscPrefix,
    modifyOtherKeysState2,
    kittyFlags,
    macosOptionAsAlt,
    backarrowKeyMode,
  ];
}
