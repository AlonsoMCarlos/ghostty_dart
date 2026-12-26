import 'package:flutter/services.dart';
import 'package:ghostty_dart/ghostty_dart.dart';

/// The libghostty-vt key for a Flutter physical key (ADR 0011, Input).
///
/// Both follow the W3C UI Events `KeyboardEvent.code` names over USB HID
/// usages, so the mapping is static and does not depend on the keyboard
/// layout: the key labelled "ф" on a Russian layout is [VtKey.a]. Keys
/// libghostty-vt does not know become [VtKey.unidentified]. Never exported.
VtKey vtKeyForPhysicalKey(PhysicalKeyboardKey key) =>
    physicalKeyToVtKey[key] ?? VtKey.unidentified;

/// The static table behind [vtKeyForPhysicalKey]: every [VtKey] whose W3C name
/// Flutter also has.
///
/// Unmodifiable (`const` is impossible because [PhysicalKeyboardKey] overrides
/// `==`). Never exported.
///
/// Flutter has no physical key for `NumpadSeparator`, the navigation
/// variants of the numpad (`NumpadUp` ... `NumpadPageDown`, which W3C
/// reports as the digit keys with Num Lock off) or `F25`.
final Map<PhysicalKeyboardKey, VtKey> physicalKeyToVtKey = Map.unmodifiable({
  PhysicalKeyboardKey.backquote: VtKey.backquote,
  PhysicalKeyboardKey.backslash: VtKey.backslash,
  PhysicalKeyboardKey.bracketLeft: VtKey.bracketLeft,
  PhysicalKeyboardKey.bracketRight: VtKey.bracketRight,
  PhysicalKeyboardKey.comma: VtKey.comma,
  PhysicalKeyboardKey.digit0: VtKey.digit0,
  PhysicalKeyboardKey.digit1: VtKey.digit1,
  PhysicalKeyboardKey.digit2: VtKey.digit2,
  PhysicalKeyboardKey.digit3: VtKey.digit3,
  PhysicalKeyboardKey.digit4: VtKey.digit4,
  PhysicalKeyboardKey.digit5: VtKey.digit5,
  PhysicalKeyboardKey.digit6: VtKey.digit6,
  PhysicalKeyboardKey.digit7: VtKey.digit7,
  PhysicalKeyboardKey.digit8: VtKey.digit8,
  PhysicalKeyboardKey.digit9: VtKey.digit9,
  PhysicalKeyboardKey.equal: VtKey.equal,
  PhysicalKeyboardKey.intlBackslash: VtKey.intlBackslash,
  PhysicalKeyboardKey.intlRo: VtKey.intlRo,
  PhysicalKeyboardKey.intlYen: VtKey.intlYen,
  PhysicalKeyboardKey.keyA: VtKey.a,
  PhysicalKeyboardKey.keyB: VtKey.b,
  PhysicalKeyboardKey.keyC: VtKey.c,
  PhysicalKeyboardKey.keyD: VtKey.d,
  PhysicalKeyboardKey.keyE: VtKey.e,
  PhysicalKeyboardKey.keyF: VtKey.f,
  PhysicalKeyboardKey.keyG: VtKey.g,
  PhysicalKeyboardKey.keyH: VtKey.h,
  PhysicalKeyboardKey.keyI: VtKey.i,
  PhysicalKeyboardKey.keyJ: VtKey.j,
  PhysicalKeyboardKey.keyK: VtKey.k,
  PhysicalKeyboardKey.keyL: VtKey.l,
  PhysicalKeyboardKey.keyM: VtKey.m,
  PhysicalKeyboardKey.keyN: VtKey.n,
  PhysicalKeyboardKey.keyO: VtKey.o,
  PhysicalKeyboardKey.keyP: VtKey.p,
  PhysicalKeyboardKey.keyQ: VtKey.q,
  PhysicalKeyboardKey.keyR: VtKey.r,
  PhysicalKeyboardKey.keyS: VtKey.s,
  PhysicalKeyboardKey.keyT: VtKey.t,
  PhysicalKeyboardKey.keyU: VtKey.u,
  PhysicalKeyboardKey.keyV: VtKey.v,
  PhysicalKeyboardKey.keyW: VtKey.w,
  PhysicalKeyboardKey.keyX: VtKey.x,
  PhysicalKeyboardKey.keyY: VtKey.y,
  PhysicalKeyboardKey.keyZ: VtKey.z,
  PhysicalKeyboardKey.minus: VtKey.minus,
  PhysicalKeyboardKey.period: VtKey.period,
  PhysicalKeyboardKey.quote: VtKey.quote,
  PhysicalKeyboardKey.semicolon: VtKey.semicolon,
  PhysicalKeyboardKey.slash: VtKey.slash,
  PhysicalKeyboardKey.altLeft: VtKey.altLeft,
  PhysicalKeyboardKey.altRight: VtKey.altRight,
  PhysicalKeyboardKey.backspace: VtKey.backspace,
  PhysicalKeyboardKey.capsLock: VtKey.capsLock,
  PhysicalKeyboardKey.contextMenu: VtKey.contextMenu,
  PhysicalKeyboardKey.controlLeft: VtKey.controlLeft,
  PhysicalKeyboardKey.controlRight: VtKey.controlRight,
  PhysicalKeyboardKey.enter: VtKey.enter,
  PhysicalKeyboardKey.metaLeft: VtKey.metaLeft,
  PhysicalKeyboardKey.metaRight: VtKey.metaRight,
  PhysicalKeyboardKey.shiftLeft: VtKey.shiftLeft,
  PhysicalKeyboardKey.shiftRight: VtKey.shiftRight,
  PhysicalKeyboardKey.space: VtKey.space,
  PhysicalKeyboardKey.tab: VtKey.tab,
  PhysicalKeyboardKey.convert: VtKey.convert,
  PhysicalKeyboardKey.kanaMode: VtKey.kanaMode,
  PhysicalKeyboardKey.nonConvert: VtKey.nonConvert,
  PhysicalKeyboardKey.delete: VtKey.delete,
  PhysicalKeyboardKey.end: VtKey.end,
  PhysicalKeyboardKey.help: VtKey.help,
  PhysicalKeyboardKey.home: VtKey.home,
  PhysicalKeyboardKey.insert: VtKey.insert,
  PhysicalKeyboardKey.pageDown: VtKey.pageDown,
  PhysicalKeyboardKey.pageUp: VtKey.pageUp,
  PhysicalKeyboardKey.arrowDown: VtKey.arrowDown,
  PhysicalKeyboardKey.arrowLeft: VtKey.arrowLeft,
  PhysicalKeyboardKey.arrowRight: VtKey.arrowRight,
  PhysicalKeyboardKey.arrowUp: VtKey.arrowUp,
  PhysicalKeyboardKey.numLock: VtKey.numLock,
  PhysicalKeyboardKey.numpad0: VtKey.numpad0,
  PhysicalKeyboardKey.numpad1: VtKey.numpad1,
  PhysicalKeyboardKey.numpad2: VtKey.numpad2,
  PhysicalKeyboardKey.numpad3: VtKey.numpad3,
  PhysicalKeyboardKey.numpad4: VtKey.numpad4,
  PhysicalKeyboardKey.numpad5: VtKey.numpad5,
  PhysicalKeyboardKey.numpad6: VtKey.numpad6,
  PhysicalKeyboardKey.numpad7: VtKey.numpad7,
  PhysicalKeyboardKey.numpad8: VtKey.numpad8,
  PhysicalKeyboardKey.numpad9: VtKey.numpad9,
  PhysicalKeyboardKey.numpadAdd: VtKey.numpadAdd,
  PhysicalKeyboardKey.numpadBackspace: VtKey.numpadBackspace,
  PhysicalKeyboardKey.numpadClear: VtKey.numpadClear,
  PhysicalKeyboardKey.numpadClearEntry: VtKey.numpadClearEntry,
  PhysicalKeyboardKey.numpadComma: VtKey.numpadComma,
  PhysicalKeyboardKey.numpadDecimal: VtKey.numpadDecimal,
  PhysicalKeyboardKey.numpadDivide: VtKey.numpadDivide,
  PhysicalKeyboardKey.numpadEnter: VtKey.numpadEnter,
  PhysicalKeyboardKey.numpadEqual: VtKey.numpadEqual,
  PhysicalKeyboardKey.numpadMemoryAdd: VtKey.numpadMemoryAdd,
  PhysicalKeyboardKey.numpadMemoryClear: VtKey.numpadMemoryClear,
  PhysicalKeyboardKey.numpadMemoryRecall: VtKey.numpadMemoryRecall,
  PhysicalKeyboardKey.numpadMemoryStore: VtKey.numpadMemoryStore,
  PhysicalKeyboardKey.numpadMemorySubtract: VtKey.numpadMemorySubtract,
  PhysicalKeyboardKey.numpadMultiply: VtKey.numpadMultiply,
  PhysicalKeyboardKey.numpadParenLeft: VtKey.numpadParenLeft,
  PhysicalKeyboardKey.numpadParenRight: VtKey.numpadParenRight,
  PhysicalKeyboardKey.numpadSubtract: VtKey.numpadSubtract,
  PhysicalKeyboardKey.escape: VtKey.escape,
  PhysicalKeyboardKey.f1: VtKey.f1,
  PhysicalKeyboardKey.f2: VtKey.f2,
  PhysicalKeyboardKey.f3: VtKey.f3,
  PhysicalKeyboardKey.f4: VtKey.f4,
  PhysicalKeyboardKey.f5: VtKey.f5,
  PhysicalKeyboardKey.f6: VtKey.f6,
  PhysicalKeyboardKey.f7: VtKey.f7,
  PhysicalKeyboardKey.f8: VtKey.f8,
  PhysicalKeyboardKey.f9: VtKey.f9,
  PhysicalKeyboardKey.f10: VtKey.f10,
  PhysicalKeyboardKey.f11: VtKey.f11,
  PhysicalKeyboardKey.f12: VtKey.f12,
  PhysicalKeyboardKey.f13: VtKey.f13,
  PhysicalKeyboardKey.f14: VtKey.f14,
  PhysicalKeyboardKey.f15: VtKey.f15,
  PhysicalKeyboardKey.f16: VtKey.f16,
  PhysicalKeyboardKey.f17: VtKey.f17,
  PhysicalKeyboardKey.f18: VtKey.f18,
  PhysicalKeyboardKey.f19: VtKey.f19,
  PhysicalKeyboardKey.f20: VtKey.f20,
  PhysicalKeyboardKey.f21: VtKey.f21,
  PhysicalKeyboardKey.f22: VtKey.f22,
  PhysicalKeyboardKey.f23: VtKey.f23,
  PhysicalKeyboardKey.f24: VtKey.f24,
  PhysicalKeyboardKey.fn: VtKey.fn,
  PhysicalKeyboardKey.fnLock: VtKey.fnLock,
  PhysicalKeyboardKey.printScreen: VtKey.printScreen,
  PhysicalKeyboardKey.scrollLock: VtKey.scrollLock,
  PhysicalKeyboardKey.pause: VtKey.pause,
  PhysicalKeyboardKey.browserBack: VtKey.browserBack,
  PhysicalKeyboardKey.browserFavorites: VtKey.browserFavorites,
  PhysicalKeyboardKey.browserForward: VtKey.browserForward,
  PhysicalKeyboardKey.browserHome: VtKey.browserHome,
  PhysicalKeyboardKey.browserRefresh: VtKey.browserRefresh,
  PhysicalKeyboardKey.browserSearch: VtKey.browserSearch,
  PhysicalKeyboardKey.browserStop: VtKey.browserStop,
  PhysicalKeyboardKey.eject: VtKey.eject,
  PhysicalKeyboardKey.launchApp1: VtKey.launchApp1,
  PhysicalKeyboardKey.launchApp2: VtKey.launchApp2,
  PhysicalKeyboardKey.launchMail: VtKey.launchMail,
  PhysicalKeyboardKey.mediaPlayPause: VtKey.mediaPlayPause,
  PhysicalKeyboardKey.mediaSelect: VtKey.mediaSelect,
  PhysicalKeyboardKey.mediaStop: VtKey.mediaStop,
  PhysicalKeyboardKey.mediaTrackNext: VtKey.mediaTrackNext,
  PhysicalKeyboardKey.mediaTrackPrevious: VtKey.mediaTrackPrevious,
  PhysicalKeyboardKey.power: VtKey.power,
  PhysicalKeyboardKey.sleep: VtKey.sleep,
  PhysicalKeyboardKey.audioVolumeDown: VtKey.audioVolumeDown,
  PhysicalKeyboardKey.audioVolumeMute: VtKey.audioVolumeMute,
  PhysicalKeyboardKey.audioVolumeUp: VtKey.audioVolumeUp,
  PhysicalKeyboardKey.wakeUp: VtKey.wakeUp,
  PhysicalKeyboardKey.copy: VtKey.copy,
  PhysicalKeyboardKey.cut: VtKey.cut,
  PhysicalKeyboardKey.paste: VtKey.paste,
});

/// The libghostty-vt key for [event]: its physical key, or its logical key
/// when the physical key has no USB HID usage.
///
/// Android virtual keyboards (Gboard, AOSP) and `adb shell input` report
/// non-text keys without a scan code, so Flutter puts the Android keycode in
/// its Android plane instead of a USB HID usage (`LogicalKeyboardKey.androidPlane`
/// + `scanCode`, `0x1100000000` when the scan code is 0). [physicalKeyToVtKey]
/// cannot map those, while the logical key still names the key.
///
/// Text keys are not in [logicalKeyToVtKey]: their key depends on the layout,
/// so their `character` and the platform text input stay in charge (tested).
/// Never exported.
VtKey vtKeyForEvent(KeyEvent event) =>
    physicalKeyToVtKey[event.physicalKey] ??
    logicalKeyToVtKey[event.logicalKey] ??
    VtKey.unidentified;

/// The non-text logical keys behind [vtKeyForEvent]'s fallback.
///
/// Every key here is layout independent (Backspace, Delete, the arrows,
/// Enter, Escape, Tab and the function keys), so a virtual keyboard can send
/// it without a scan code. Never exported.
final Map<LogicalKeyboardKey, VtKey> logicalKeyToVtKey = Map.unmodifiable({
  LogicalKeyboardKey.backspace: VtKey.backspace,
  LogicalKeyboardKey.delete: VtKey.delete,
  LogicalKeyboardKey.insert: VtKey.insert,
  LogicalKeyboardKey.home: VtKey.home,
  LogicalKeyboardKey.end: VtKey.end,
  LogicalKeyboardKey.pageUp: VtKey.pageUp,
  LogicalKeyboardKey.pageDown: VtKey.pageDown,
  LogicalKeyboardKey.arrowUp: VtKey.arrowUp,
  LogicalKeyboardKey.arrowDown: VtKey.arrowDown,
  LogicalKeyboardKey.arrowLeft: VtKey.arrowLeft,
  LogicalKeyboardKey.arrowRight: VtKey.arrowRight,
  LogicalKeyboardKey.escape: VtKey.escape,
  LogicalKeyboardKey.tab: VtKey.tab,
  LogicalKeyboardKey.enter: VtKey.enter,
  LogicalKeyboardKey.numpadEnter: VtKey.numpadEnter,
  LogicalKeyboardKey.f1: VtKey.f1,
  LogicalKeyboardKey.f2: VtKey.f2,
  LogicalKeyboardKey.f3: VtKey.f3,
  LogicalKeyboardKey.f4: VtKey.f4,
  LogicalKeyboardKey.f5: VtKey.f5,
  LogicalKeyboardKey.f6: VtKey.f6,
  LogicalKeyboardKey.f7: VtKey.f7,
  LogicalKeyboardKey.f8: VtKey.f8,
  LogicalKeyboardKey.f9: VtKey.f9,
  LogicalKeyboardKey.f10: VtKey.f10,
  LogicalKeyboardKey.f11: VtKey.f11,
  LogicalKeyboardKey.f12: VtKey.f12,
  LogicalKeyboardKey.f13: VtKey.f13,
  LogicalKeyboardKey.f14: VtKey.f14,
  LogicalKeyboardKey.f15: VtKey.f15,
  LogicalKeyboardKey.f16: VtKey.f16,
  LogicalKeyboardKey.f17: VtKey.f17,
  LogicalKeyboardKey.f18: VtKey.f18,
  LogicalKeyboardKey.f19: VtKey.f19,
  LogicalKeyboardKey.f20: VtKey.f20,
  LogicalKeyboardKey.f21: VtKey.f21,
  LogicalKeyboardKey.f22: VtKey.f22,
  LogicalKeyboardKey.f23: VtKey.f23,
  LogicalKeyboardKey.f24: VtKey.f24,
});

/// The libghostty-vt key for [key] when the physical key has no USB HID usage,
/// else `null`.
///
/// Never exported.
VtKey? vtKeyForLogicalKey(LogicalKeyboardKey key) => logicalKeyToVtKey[key];
