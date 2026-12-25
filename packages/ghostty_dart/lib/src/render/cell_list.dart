/// `CellList`: the packed cells of one row, as `PackedCell` ints.
library;

export 'cell_list_native.dart'
    if (dart.library.js_interop) 'cell_list_web.dart';
