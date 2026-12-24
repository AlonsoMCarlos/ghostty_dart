/// The native side of `../wide_ints.dart`.
library;

import '../bindings.g.dart';
import 'ffi.dart';

/// The largest int that holds a native 64-bit count exactly.
const int maxExactInt = 0x7FFFFFFFFFFFFFFF;

/// `ghostty_cell_get` of the cell stored at [cell].
int cellGet(Pointer<Uint64> cell, int data, Pointer<Void> out) =>
    ghostty_cell_get(cell.value, data, out);

/// `ghostty_cell_get_multi` of the cell stored at [cell].
int cellGetMulti(
  Pointer<Uint64> cell,
  int count,
  Pointer<UnsignedInt> keys,
  Pointer<Pointer<Void>> values,
) => ghostty_cell_get_multi(cell.value, count, keys, values, nullptr);

/// `ghostty_row_get_multi` of the row stored at [row].
int rowGetMulti(
  Pointer<Uint64> row,
  int count,
  Pointer<UnsignedInt> keys,
  Pointer<Pointer<Void>> values,
) => ghostty_row_get_multi(row.value, count, keys, values, nullptr);

/// `ghostty_kitty_graphics_animation_tick`.
int animationTick(
  GhosttyKittyGraphics storage,
  int nowMs,
  Pointer<Uint64> next,
) => ghostty_kitty_graphics_animation_tick(storage, nowMs, next);
