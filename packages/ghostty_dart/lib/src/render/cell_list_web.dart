/// The web side of `cell_list.dart`: JavaScript has no 64-bit integer lists,
/// so each cell is two 32-bit words.
library;

import 'dart:typed_data';

import '../ffi/ffi.dart';

/// A row's packed cells.
extension type const CellList._(Uint32List _words) {
  /// [length] zeroed cells.
  CellList(int length) : this._(Uint32List(length * 2));

  /// The number of cells.
  int get length => _words.length >>> 1;

  /// Cell [x].
  ///
  /// Only its low 48 bits, which are all the canonical layout uses: an int
  /// compiled to JavaScript is exact only up to 2^53.
  int operator [](int x) =>
      _words[x * 2] + (_words[x * 2 + 1] & 0xFFFF) * 0x100000000;

  /// Replaces cell [x].
  void operator []=(int x, int cell) {
    _words[x * 2] = cell & 0xFFFFFFFF;
    _words[x * 2 + 1] = cell ~/ 0x100000000;
  }
}

/// A copy of the [length] cells at [cells], in [reuse] if it has that length.
///
/// A copy, because a view of the module's memory stops working when that
/// memory grows, which any other call into the library may cause.
CellList readCells(Pointer<Uint64> cells, int length, CellList reuse) {
  final words = cells.cast<Uint32>().asTypedList(length * 2);
  if (reuse.length != length) return CellList._(Uint32List.fromList(words));
  reuse._words.setAll(0, words);
  return reuse;
}

/// The first [length] cells of [cells], sharing its memory.
CellList firstCells(CellList cells, int length) =>
    CellList._(Uint32List.sublistView(cells._words, 0, length * 2));
