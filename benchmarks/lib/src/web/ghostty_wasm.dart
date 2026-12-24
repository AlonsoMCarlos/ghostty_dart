/// The smallest `dart:js_interop` driver of upstream's `ghostty-vt.wasm` that
/// the web benchmark needs. A feasibility probe, not the package's web
/// backend: it has no finalizers and no error mapping.
///
/// Offsets and enum values are the wasm32 ABI of libghostty-vt 1.1.0
/// (`src/terminal/c/abi/wasm32-freestanding.json` and the C headers).
library;

// The members of the module keep their C names.
// ignore_for_file: non_constant_identifier_names

import 'dart:js_interop';
import 'dart:typed_data';

import '../workloads.dart';

@JS('WebAssembly.compileStreaming')
external JSPromise<JSObject> _compileStreaming(JSPromise<JSObject> response);

@JS('WebAssembly.instantiate')
external JSPromise<_Instance> _instantiate(JSObject module);

@JS('WebAssembly.Module')
extension type _Module._(JSObject _) implements JSObject {
  external factory _Module(JSUint8Array bytes);
}

@JS('WebAssembly.Instance')
extension type _Instance._(JSObject _) implements JSObject {
  external factory _Instance(JSObject module, JSObject imports);
  external _Exports get exports;
}

@JS()
external JSPromise<JSObject> fetch(String url);

/// The typed-array members `dart:js_interop` does not declare.
extension on JSTypedArray {
  external int get length;
  external void set(JSTypedArray source, int offset);
}

extension on JSUint8Array {
  external JSUint8Array slice(int start, int end);
}

extension type _Memory._(JSObject _) implements JSObject {
  external JSArrayBuffer get buffer;
}

extension type _Table._(JSObject _) implements JSObject {
  external int grow(int count);
  external void set(int index, JSAny function);
}

extension type _Exports._(JSObject _) implements JSObject {
  external _Memory get memory;
  @JS('__indirect_function_table')
  external _Table get table;

  /// The function a callback trampoline exports.
  external JSAny get f;

  external int ghostty_wasm_alloc(int length);
  external void ghostty_wasm_free(int pointer, int length);
  external void ghostty_free(int allocator, int pointer, int length);

  external int ghostty_terminal_new(int allocator, int out, int cols, int rows);
  external void ghostty_terminal_free(int terminal);
  external int ghostty_terminal_set(int terminal, int option, int value);
  external void ghostty_terminal_vt_write(int terminal, int data, int length);

  external int ghostty_formatter_terminal_new(int allocator, int out, int t);
  external int ghostty_formatter_set(int formatter, int option, int value);
  external int ghostty_formatter_format_alloc(int f, int a, int out, int len);
  external void ghostty_formatter_free(int formatter);

  external int ghostty_render_state_new(int allocator, int out);
  external void ghostty_render_state_free(int state);
  external int ghostty_render_state_update(int state, int terminal);
  external int ghostty_render_state_clean(int state);
  external int ghostty_render_state_get(int state, int data, int out);
  external int ghostty_render_state_row_iterator_new(int allocator, int out);
  external void ghostty_render_state_row_iterator_free(int iterator);
  external int ghostty_render_state_row_iterator_next_dirty(int it, int outY);
  external int ghostty_render_state_row_get(int iterator, int data, int out);
}

/// How [WasmRenderState.readDirtyRows] gets at a row's cells.
enum CellRead {
  /// Index a typed-list view of the module's memory.
  view,

  /// Copy the row into a Dart list first, then index that.
  copy,
}

/// One instance of the module.
final class GhosttyWasm {
  GhosttyWasm._(this._exports) {
    _slot = _exports.ghostty_wasm_alloc(16);
  }

  /// Fetches, compiles and instantiates the module at [url]; the times are in
  /// milliseconds.
  static Future<(GhosttyWasm, {double compile, double instantiate})> load(
    String url,
  ) async {
    final watch = Stopwatch()..start();
    final module = await _compileStreaming(fetch(url)).toDart;
    final compiled = watch.elapsedMicroseconds;
    final instance = await _instantiate(module).toDart;
    final ready = watch.elapsedMicroseconds;
    return (
      GhosttyWasm._(instance.exports),
      compile: compiled / 1000,
      instantiate: (ready - compiled) / 1000,
    );
  }

  final _Exports _exports;

  /// 16 bytes for out-parameters.
  late final int _slot;

  JSUint8Array? _bytes;
  JSUint32Array? _words;

  /// The size of the linear memory in bytes.
  int get memoryBytes => _exports.memory.buffer.toDart.lengthInBytes;

  /// A byte view of the whole memory. Growing the memory detaches the old
  /// buffer, whose views then have length 0.
  JSUint8Array get _memory8 {
    final cached = _bytes;
    if (cached != null && cached.length != 0) return cached;
    return _bytes = JSUint8Array(_exports.memory.buffer);
  }

  JSUint32Array get _memory32 {
    final cached = _words;
    if (cached != null && cached.length != 0) return cached;
    return _words = JSUint32Array(_exports.memory.buffer);
  }

  int _word(int address) => _memory32.toDart[address >> 2];

  void _setWord(int address, int value) =>
      _memory32.toDart[address >> 2] = value;

  int _create(int Function(int out) create) {
    _setWord(_slot, 0);
    _check(create(_slot));
    return _word(_slot);
  }

  static void _check(int result) {
    if (result != 0) throw StateError('libghostty-vt error $result');
  }

  /// Puts [callback], a JavaScript function that takes [parameters] `i32`s
  /// and returns nothing, in the module's function table and returns its
  /// index: the "function pointer" the C API takes.
  ///
  /// A table only holds WebAssembly functions, and `WebAssembly.Function` is
  /// not in every browser. So this instantiates a tiny module that imports
  /// the function and exports it again.
  int addCallback(JSFunction callback, {required int parameters}) {
    final typeLength = 3 + parameters + 1;
    final bytes = Uint8List.fromList([
      0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, // magic, version
      0x01, typeLength, 0x01, 0x60, parameters, // type section: (i32...) -> ()
      for (var i = 0; i < parameters; i++) 0x7f,
      0x00,
      0x02, 0x07, 0x01, 0x01, 0x65, 0x01, 0x66, 0x00, 0x00, // import e.f
      0x07, 0x05, 0x01, 0x01, 0x66, 0x00, 0x00, // export f
    ]);
    final imports =
        {
              'e': {'f': callback},
            }.jsify()!
            as JSObject;
    final instance = _Instance(_Module(bytes.toJS), imports);
    final index = _exports.table.grow(1);
    _exports.table.set(index, instance.exports.f);
    return index;
  }
}

/// A terminal of the module, set up like the benchmark's native one.
final class WasmTerminal {
  WasmTerminal(this._wasm)
    : _terminal = _wasm._create(
        (out) =>
            _wasm._exports.ghostty_terminal_new(0, out, benchCols, benchRows),
      ) {
    _setSize(_optScrollbackMaxBytes, 0xFFFFFFFF); // SIZE_MAX: no limit
    _setSize(_optScrollbackMaxLines, benchScrollback);
  }

  static const _optWritePty = 2;
  static const _optScrollbackMaxBytes = 28;
  static const _optScrollbackMaxLines = 29;

  final GhosttyWasm _wasm;
  final int _terminal;
  int _input = 0;
  int _inputCapacity = 0;

  void _setSize(int option, int value) {
    _wasm._setWord(_wasm._slot, value);
    GhosttyWasm._check(
      _wasm._exports.ghostty_terminal_set(_terminal, option, _wasm._slot),
    );
  }

  /// `ghostty_terminal_vt_write`: one copy into the module's memory (plus the
  /// copy `toJS` makes when dart2wasm holds [bytes] on the Dart heap).
  void write(Uint8List bytes) {
    final length = bytes.length;
    if (length > _inputCapacity) {
      if (_input != 0) _wasm._exports.ghostty_wasm_free(_input, _inputCapacity);
      _inputCapacity = length < 4096 ? 4096 : length;
      _input = _wasm._exports.ghostty_wasm_alloc(_inputCapacity);
    }
    _wasm._memory8.set(bytes.toJS, _input);
    _wasm._exports.ghostty_terminal_vt_write(_terminal, _input, length);
  }

  /// Calls [onReply] with what the terminal answers to the program.
  void onWritePty(void Function(Uint8List reply) onReply) {
    void callback(int terminal, int userdata, int data, int length) {
      final view = _wasm._memory8.toDart;
      onReply(
        Uint8List.fromList(Uint8List.sublistView(view, data, data + length)),
      );
    }

    final index = _wasm.addCallback(callback.toJS, parameters: 4);
    GhosttyWasm._check(
      _wasm._exports.ghostty_terminal_set(_terminal, _optWritePty, index),
    );
  }

  /// The screen and scrollback as VT sequences, styles included.
  Uint8List formatVt() {
    final x = _wasm._exports;
    final formatter = _wasm._create(
      (out) => x.ghostty_formatter_terminal_new(0, out, _terminal),
    );
    _wasm._setWord(_wasm._slot, 1); // GHOSTTY_FORMATTER_FORMAT_VT
    GhosttyWasm._check(x.ghostty_formatter_set(formatter, 1, _wasm._slot));
    GhosttyWasm._check(
      x.ghostty_formatter_format_alloc(
        formatter,
        0,
        _wasm._slot,
        _wasm._slot + 4,
      ),
    );
    final data = _wasm._word(_wasm._slot);
    final length = _wasm._word(_wasm._slot + 4);
    final copy = _wasm._memory8.slice(data, data + length);
    x
      ..ghostty_free(0, data, length)
      ..ghostty_formatter_free(formatter);
    return copy.toDart;
  }

  void dispose() {
    if (_input != 0) _wasm._exports.ghostty_wasm_free(_input, _inputCapacity);
    _wasm._exports.ghostty_terminal_free(_terminal);
  }
}

/// A render state, read the way the Flutter widget reads one per frame.
final class WasmRenderState {
  WasmRenderState(this._wasm)
    : _state = _wasm._create(
        (out) => _wasm._exports.ghostty_render_state_new(0, out),
      ),
      _iterator = _wasm._create(
        (out) => _wasm._exports.ghostty_render_state_row_iterator_new(0, out),
      );

  static const _dataRowIterator = 4;
  static const _rowDataCellsRaw = 5;

  final GhosttyWasm _wasm;
  final int _state;
  final int _iterator;
  final _row = Uint32List(benchCols * 2);

  /// `ghostty_render_state_update`.
  void update(WasmTerminal terminal) => GhosttyWasm._check(
    _wasm._exports.ghostty_render_state_update(_state, terminal._terminal),
  );

  /// `ghostty_render_state_clean`.
  void clean() =>
      GhosttyWasm._check(_wasm._exports.ghostty_render_state_clean(_state));

  /// Decodes the codepoint, style id and width of every cell of the dirty
  /// rows, and returns how many rows there were and a checksum.
  ///
  /// A cell is 64 bits. It is read as two 32-bit halves, because integers
  /// are doubles in JavaScript (53 bits, and 32 for bitwise operators).
  (int rows, int checksum) readDirtyRows(CellRead read) {
    final x = _wasm._exports;
    final slot = _wasm._slot;
    _wasm._setWord(slot, _iterator);
    GhosttyWasm._check(
      x.ghostty_render_state_get(_state, _dataRowIterator, slot),
    );
    var rows = 0;
    var sum = 0;
    while (x.ghostty_render_state_row_iterator_next_dirty(_iterator, slot) !=
        0) {
      rows++;
      GhosttyWasm._check(
        x.ghostty_render_state_row_get(_iterator, _rowDataCellsRaw, slot),
      );
      final words = _wasm._memory32.toDart;
      final first = words[slot >> 2] >> 2;
      final count = words[(slot >> 2) + 1];
      // Two call sites, so each loop sees one concrete list type.
      switch (read) {
        case CellRead.view:
          sum = _decode(words, first, count, sum);
        case CellRead.copy:
          _row.setRange(0, count * 2, words, first);
          sum = _decode(_row, 0, count, sum);
      }
    }
    return (rows, sum);
  }

  @pragma('wasm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  static int _decode(Uint32List cells, int base, int count, int sum) {
    for (var i = 0; i < count; i++) {
      final low = cells[base + 2 * i];
      final high = cells[base + 2 * i + 1];
      final codepoint = low & 3 <= 1 ? low >>> 2 & 0x1FFFFF : 0;
      final styleId = low >>> 26 | (high & 0x3FF) << 6;
      final width = high >>> 10 & 3;
      sum = sum * 31 + codepoint + styleId + width & 0xFFFFFF;
    }
    return sum;
  }

  void dispose() {
    _wasm._exports
      ..ghostty_render_state_row_iterator_free(_iterator)
      ..ghostty_render_state_free(_state);
  }
}
