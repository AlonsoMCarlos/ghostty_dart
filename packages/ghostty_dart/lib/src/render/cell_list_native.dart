/// The native side of `cell_list.dart`: a plain list of 64-bit ints.
library;

import 'dart:typed_data';

import '../ffi/ffi.dart';

/// A row's packed cells.
typedef CellList = Uint64List;

/// The [length] cells at [cells], without copying: valid only while the library
/// keeps them.
///
/// [reuse] is for the web.
CellList readCells(Pointer<Uint64> cells, int length, CellList reuse) =>
    cells.asTypedList(length);

/// The first [length] cells of [cells], sharing its memory.
CellList firstCells(CellList cells, int length) =>
    Uint64List.sublistView(cells, 0, length);
