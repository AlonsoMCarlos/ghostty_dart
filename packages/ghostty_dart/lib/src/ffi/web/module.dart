/// The loaded libghostty-vt WebAssembly module: its exports, its memory and
/// its function table.
library;

import 'dart:js_interop';
import 'dart:typed_data';

import 'bindings.g.dart' show WasmExports;

@JS('WebAssembly.compile')
external JSPromise<JSObject> _compile(JSUint8Array bytes);

@JS('WebAssembly.compileStreaming')
external JSPromise<JSObject> _compileStreaming(JSPromise<_Response> response);

@JS('WebAssembly.instantiate')
external JSPromise<_Instance> _instantiate(JSObject module);

@JS('WebAssembly.Module')
extension type _Module._(JSObject _) implements JSObject {
  external factory _Module(JSUint8Array bytes);
}

@JS('WebAssembly.Instance')
extension type _Instance._(JSObject _) implements JSObject {
  external factory _Instance(JSObject module, JSObject imports);
  external WasmExports get exports;
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url);

extension type _Response._(JSObject _) implements JSObject {
  external bool get ok;
  external int get status;
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _Headers._(JSObject _) implements JSObject {
  external String? get(String name);
}

extension type _Memory._(JSObject _) implements JSObject {
  external _Buffer get buffer;
}

extension type _Buffer._(JSObject _) implements JSObject {
  external int get byteLength;
}

extension type _Table._(JSObject _) implements JSObject {
  external int grow(int count);
  external JSFunction get(int index);
  external void set(int index, JSAny? function);
}

/// The exports that are not C functions.
extension type _ModuleExports._(JSObject _) implements JSObject {
  external _Memory get memory;
  @JS('__indirect_function_table')
  external _Table get table;
}

extension type _TrampolineExports._(JSObject _) implements JSObject {
  external JSAny get f;
}

extension type _Imports._(JSObject _) implements JSObject {
  external factory _Imports({_ImportedFunction e});
}

extension type _ImportedFunction._(JSObject _) implements JSObject {
  external factory _ImportedFunction({JSFunction f});
}

WasmExports? _exports;
late _Memory _memory;
late _Table _table;

/// Whether the module is loaded.
bool get isModuleLoaded => _exports != null;

/// The module's C functions. Throws [StateError] before the module is loaded.
///
/// Every call may grow the module's memory, which detaches the views below,
/// so reading this marks them stale.
WasmExports get wasm {
  _stale = true;
  return _exports ??
      (throw StateError(
        'libghostty-vt is not loaded: on the web, await '
        'loadVtLibrary() (in Flutter, ensureVtInitialized()) in main',
      ));
}

/// Compiles and instantiates the module from [bytes], or by fetching [url].
Future<void> loadModule({Uint8List? bytes, required Uri Function() url}) async {
  final module = bytes == null
      ? await _compileFrom(url())
      : await _compile(bytes.toJS).toDart;
  final exports = (await _instantiate(module).toDart).exports;
  final extra = _ModuleExports._(exports);
  _memory = extra.memory;
  _table = extra.table;
  _exports = exports;
  _stale = true;
}

Future<JSObject> _compileFrom(Uri url) async {
  final response = await _fetch('$url').toDart;
  if (!response.ok) {
    throw StateError('Cannot load $url: HTTP status ${response.status}');
  }
  // Streaming compilation insists on the right MIME type, which simple
  // servers do not send.
  final type = response.headers.get('Content-Type') ?? '';
  if (type.split(';').first.trim() == 'application/wasm') {
    return _compileStreaming(Future.value(response).toJS).toDart;
  }
  final buffer = (await response.arrayBuffer().toDart).toDart;
  return _compile(buffer.asUint8List().toJS).toDart;
}

// ---------------------------------------------------------------------------
// Memory
// ---------------------------------------------------------------------------

/// Whether the module ran since the views below were last checked.
bool _stale = true;
int _size = -1;
Uint8List _heap8 = Uint8List(0);
Uint16List _heap16 = Uint16List(0);
Uint32List _heap32 = Uint32List(0);
ByteData _heap = ByteData(0);

/// Rebuilds the views if the module's memory grew: growing detaches the
/// buffer they were made from. Memory only ever grows, so its size tells.
void _refresh() {
  _stale = false;
  final buffer = _memory.buffer;
  final size = buffer.byteLength;
  if (size == _size) return;
  _size = size;
  final data = (buffer as JSArrayBuffer).toDart;
  _heap8 = data.asUint8List();
  _heap16 = data.asUint16List();
  _heap32 = data.asUint32List();
  _heap = data.asByteData();
}

/// Tells the memory accessors that the module may have run, for entries that
/// do not go through [wasm]: callbacks, and functions called by address.
void markMemoryStale() => _stale = true;

/// The module's memory as bytes, 16-bit and 32-bit words. Use a view at once
/// and do not keep it: the next call into the module may detach it.
Uint8List get heap8 {
  if (_stale) _refresh();
  return _heap8;
}

/// See [heap8]. Index with `address >> 1`.
Uint16List get heap16 {
  if (_stale) _refresh();
  return _heap16;
}

/// See [heap8]. Index with `address >> 2`.
Uint32List get heap32 {
  if (_stale) _refresh();
  return _heap32;
}

/// See [heap8].
ByteData get heap {
  if (_stale) _refresh();
  return _heap;
}

// The C ABI aligns every value to its size, so the typed lists can be used
// directly. `>>> n` rather than `~/`: addresses are unsigned 32-bit.

/// Reads a `uint8_t` at [address].
int readU8(int address) => heap8[address];

/// Writes a `uint8_t` at [address].
void writeU8(int address, int value) => heap8[address] = value;

/// Reads a `uint16_t` at [address].
int readU16(int address) => heap16[address >>> 1];

/// Writes a `uint16_t` at [address].
void writeU16(int address, int value) => heap16[address >>> 1] = value;

/// Reads a `uint32_t`, `size_t` or pointer at [address].
int readU32(int address) => heap32[address >>> 2];

/// Writes a `uint32_t`, `size_t` or pointer at [address].
void writeU32(int address, int value) => heap32[address >>> 2] = value;

/// Writes a `size_t` at [address].
///
/// It has 32 bits here. A larger [value] is a limit the module's memory
/// cannot reach anyway, and a negative one is how native code spells
/// `SIZE_MAX`, so both become the largest size instead of wrapping around.
void writeSize(int address, int value) =>
    writeU32(address, value < 0 || value > 0xFFFFFFFF ? 0xFFFFFFFF : value);

/// Writes an `intptr_t` at [address], clamped to its 32 bits like
/// [writeSize].
void writeIntPtr(int address, int value) =>
    writeI32(address, value.clamp(-0x80000000, 0x7FFFFFFF));

/// Reads an `int8_t` at [address].
int readI8(int address) => heap.getInt8(address);

/// Writes an `int8_t` at [address].
void writeI8(int address, int value) => heap.setInt8(address, value);

/// Reads an `int32_t` at [address].
int readI32(int address) => heap.getInt32(address, Endian.little);

/// Writes an `int32_t` at [address].
void writeI32(int address, int value) =>
    heap.setInt32(address, value, Endian.little);

/// Reads a `uint64_t` at [address].
///
/// A Dart int is a double when compiled to JavaScript, which is exact only up
/// to 2^53: code that needs every bit reads two 32-bit words instead.
int readU64(int address) =>
    readU32(address) + readU32(address + 4) * 0x100000000;

/// Writes a `uint64_t` at [address]; see [readU64].
void writeU64(int address, int value) {
  writeU32(address, value & 0xFFFFFFFF);
  // Floor division, so that a negative value keeps its two's complement.
  writeU32(
    address + 4,
    ((value - value % 0x100000000) ~/ 0x100000000) & 0xFFFFFFFF,
  );
}

/// Reads a `float` at [address].
double readF32(int address) => heap.getFloat32(address, Endian.little);

/// Writes a `float` at [address].
void writeF32(int address, double value) =>
    heap.setFloat32(address, value, Endian.little);

/// Reads a `double` at [address].
double readF64(int address) => heap.getFloat64(address, Endian.little);

/// Writes a `double` at [address].
void writeF64(int address, double value) =>
    heap.setFloat64(address, value, Endian.little);

/// Copies [length] bytes from [source] to [target] inside the module.
void copyMemory(int target, int source, int length) =>
    heap8.setRange(target, target + length, heap8, source);

/// Allocations keep their size in front, because `ghostty_wasm_free` needs
/// it. 16 bytes, the module's largest alignment.
const _header = 16;

/// Allocates [bytes] bytes, aligned for any C type.
int allocateMemory(int bytes) {
  final block = wasm.ghostty_wasm_alloc(bytes + _header) & 0xFFFFFFFF;
  if (block == 0) {
    throw ArgumentError('Could not allocate $bytes bytes.');
  }
  writeU32(block, bytes + _header);
  return block + _header;
}

/// Frees a block from [allocateMemory]; 0 is ignored.
void freeMemory(int address) {
  if (address == 0) return;
  final block = address - _header;
  wasm.ghostty_wasm_free(block, readU32(block));
}

// ---------------------------------------------------------------------------
// Function table
// ---------------------------------------------------------------------------

/// Slots of closed callbacks, for reuse: a table cannot shrink.
final _freeSlots = <int>[];

/// One compiled trampoline module per signature.
final _trampolines = <(int, bool), _Module>{};

/// Puts [function] in the module's function table and returns its index,
/// which is what C uses as a function pointer. It must take [parameters]
/// `i32`s and return an `i32` ([hasResult]) or nothing.
///
/// A table only holds WebAssembly functions and `WebAssembly.Function` is not
/// in every browser, so this instantiates a tiny module that imports the
/// function and exports it again.
int addToTable(
  JSFunction function, {
  required int parameters,
  required bool hasResult,
}) {
  final module = _trampolines[(parameters, hasResult)] ??= _Module(
    _trampoline(parameters, hasResult).toJS,
  );
  final instance = _Instance(
    module,
    _Imports(e: _ImportedFunction(f: function)),
  );
  final slot = _freeSlots.isEmpty ? _table.grow(1) : _freeSlots.removeLast();
  _table.set(slot, _TrampolineExports._(instance.exports).f);
  return slot;
}

/// Empties a slot of [addToTable].
void removeFromTable(int slot) {
  _table.set(slot, null);
  _freeSlots.add(slot);
}

/// The function at [slot] of the module's table.
JSFunction tableFunction(int slot) => _table.get(slot);

/// Calls a [tableFunction].
JSAny? callTableFunction(
  JSFunction function, [
  JSAny? a,
  JSAny? b,
  JSAny? c,
  JSAny? d,
]) {
  _stale = true;
  return function.callAsFunction(null, a, b, c, d);
}

Uint8List _trampoline(int parameters, bool hasResult) {
  const i32 = 0x7f;
  final type = [
    0x01, 0x60, // one function type
    parameters, for (var i = 0; i < parameters; i++) i32,
    if (hasResult) ...[1, i32] else 0,
  ];
  return Uint8List.fromList([
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00, // magic, version
    0x01, type.length, ...type,
    0x02, 0x07, 0x01, 0x01, 0x65, 0x01, 0x66, 0x00, 0x00, // import e.f
    0x07, 0x05, 0x01, 0x01, 0x66, 0x00, 0x00, // export f
  ]);
}
