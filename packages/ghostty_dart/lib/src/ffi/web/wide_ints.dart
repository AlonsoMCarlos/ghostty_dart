/// The web side of `../wide_ints.dart`.
library;

import 'dart:js_interop';

import 'bindings.g.dart';
import 'ffi.dart';
import 'module.dart';

@JS('BigInt')
external JSBigInt _bigInt(int value);

extension on JSDataView {
  external JSBigInt getBigUint64(int offset, bool littleEndian);
}

JSBigInt _read(Pointer<Uint64> pointer) =>
    heap.toJS.getBigUint64(pointer.address, true);

/// The largest int that holds a native 64-bit count exactly
/// (`Number.MAX_SAFE_INTEGER`).
const int maxExactInt = 0x1FFFFFFFFFFFFF;

/// `ghostty_cell_get` of the cell stored at [cell].
int cellGet(Pointer<Uint64> cell, int data, Pointer<Void> out) {
  final value = _read(cell);
  return wasm.ghostty_cell_get(value, data, out.address);
}

/// `ghostty_cell_get_multi` of the cell stored at [cell].
int cellGetMulti(
  Pointer<Uint64> cell,
  int count,
  Pointer<UnsignedInt> keys,
  Pointer<Pointer<Void>> values,
) {
  final value = _read(cell);
  return wasm.ghostty_cell_get_multi(
    value,
    count,
    keys.address,
    values.address,
    0,
  );
}

/// `ghostty_row_get_multi` of the row stored at [row].
int rowGetMulti(
  Pointer<Uint64> row,
  int count,
  Pointer<UnsignedInt> keys,
  Pointer<Pointer<Void>> values,
) {
  final value = _read(row);
  return wasm.ghostty_row_get_multi(
    value,
    count,
    keys.address,
    values.address,
    0,
  );
}

/// `ghostty_kitty_graphics_animation_tick`.
int animationTick(
  GhosttyKittyGraphics storage,
  int nowMs,
  Pointer<Uint64> next,
) => wasm.ghostty_kitty_graphics_animation_tick(
  storage.address,
  _bigInt(nowMs),
  next.address,
);
