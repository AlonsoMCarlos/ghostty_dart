/// The part of `dart:ffi` and `package:ffi` this package uses, for the web.
///
/// An address is an offset in the linear memory of libghostty-vt's
/// WebAssembly module. Pointers are plain integers at run time (an extension
/// type), so pointer arithmetic does not allocate. That also means every
/// `Pointer<T>` type argument is just `int` at run time: `sizeOf` relies on
/// it, and nothing may test `is Pointer`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'bindings.g.dart' show callbackAdapters, functionAdapters, structTypes;
import 'module.dart';

/// The C types, used as type arguments only.
abstract class NativeType {}

/// `void`.
abstract final class Void extends NativeType {}

/// `char`.
abstract final class Char extends NativeType {}

/// `bool`.
abstract final class Bool extends NativeType {}

/// `int8_t`.
abstract final class Int8 extends NativeType {}

/// `uint8_t`.
abstract final class Uint8 extends NativeType {}

/// `uint16_t`.
abstract final class Uint16 extends NativeType {}

/// `int32_t`.
abstract final class Int32 extends NativeType {}

/// `uint32_t`.
abstract final class Uint32 extends NativeType {}

/// `uint64_t`.
abstract final class Uint64 extends NativeType {}

/// `int`.
abstract final class Int extends NativeType {}

/// `unsigned int`.
abstract final class UnsignedInt extends NativeType {}

/// `size_t`, 32 bits here.
abstract final class Size extends NativeType {}

/// `intptr_t`, 32 bits here.
abstract final class IntPtr extends NativeType {}

/// `uintptr_t`, 32 bits here.
abstract final class UintPtr extends NativeType {}

/// `float`.
abstract final class Float extends NativeType {}

/// `double`.
abstract final class Double extends NativeType {}

/// A C function type.
abstract final class NativeFunction<T extends Function> extends NativeType {}

/// The type of a native finalizer callback.
typedef NativeFinalizerFunction =
    NativeFunction<Void Function(Pointer<Void> token)>;

/// An incomplete C type.
abstract class Opaque extends NativeType {}

/// A C struct in the module's memory, at [address].
abstract class Struct extends NativeType {
  /// Views the struct at [address].
  Struct(this.address);

  /// Where the struct is.
  final int address;

  /// A new zeroed struct, freed when it is garbage collected.
  static T create<T extends Struct>() {
    final (:size, :view) = structTypes[T]!;
    final address = allocateMemory(size);
    heap8.fillRange(address, address + size, 0);
    final struct = view(address) as T;
    _structFinalizer.attach(struct, address);
    return struct;
  }

  static final _structFinalizer = Finalizer<int>(freeMemory);
}

/// A C union in the module's memory, at [address].
abstract class Union extends NativeType {
  /// Views the union at [address].
  Union(this.address);

  /// Where the union is.
  final int address;
}

/// Marks objects a [NativeFinalizer] may be attached to.
abstract interface class Finalizable {}

/// An address in the module's memory (or a slot of its function table).
extension type const Pointer<T>._(int _address) {
  /// The pointer to [address].
  const Pointer.fromAddress(int address) : this._(address);

  /// The address as a number.
  int get address => _address;

  /// The same address as another type.
  Pointer<U> cast<U>() => Pointer<U>._(_address);
}

/// The NULL pointer.
const Pointer<Never> nullptr = Pointer.fromAddress(0);

const _primitiveSizes = <Type, int>{
  Char: 1,
  Bool: 1,
  Int8: 1,
  Uint8: 1,
  Uint16: 2,
  Int32: 4,
  Uint32: 4,
  Uint64: 8,
  Int: 4,
  UnsignedInt: 4,
  Size: 4,
  IntPtr: 4,
  UintPtr: 4,
  Float: 4,
  Double: 8,
  int: 4, // every Pointer<T>, see the library comment
};

/// The size in bytes of [T] in the wasm32 C ABI.
int sizeOf<T>() =>
    _primitiveSizes[T] ??
    structTypes[T]?.size ??
    (throw ArgumentError.value(T, 'T', 'has no known size'));

// ---------------------------------------------------------------------------
// Reading and writing through pointers
// ---------------------------------------------------------------------------

/// Pointers to pointers.
extension PointerPointer<T> on Pointer<Pointer<T>> {
  /// The pointer at this address.
  Pointer<T> get value => Pointer._(readU32(_address));
  set value(Pointer<T> value) => writeU32(_address, value._address);

  /// The [index]th pointer from this address.
  Pointer<T> operator [](int index) => Pointer._(readU32(_address + index * 4));

  /// Writes the [index]th value.
  void operator []=(int index, Pointer<T> value) =>
      writeU32(_address + index * 4, value._address);

  /// The address [offset] pointers further.
  Pointer<Pointer<T>> operator +(int offset) =>
      Pointer._(_address + offset * 4);
}

/// Pointers to `bool`.
extension BoolPointer on Pointer<Bool> {
  /// The value at this address.
  bool get value => readU8(_address) != 0;
  set value(bool value) => writeU8(_address, value ? 1 : 0);
}

/// Pointers to `uint8_t`.
extension Uint8Pointer on Pointer<Uint8> {
  /// The value at this address.
  int get value => readU8(_address);
  set value(int value) => writeU8(_address, value);

  /// The [index]th value from this address.
  int operator [](int index) => readU8(_address + index);

  /// Writes the [index]th value.
  void operator []=(int index, int value) => writeU8(_address + index, value);

  /// The address [offset] bytes further.
  Pointer<Uint8> operator +(int offset) => Pointer._(_address + offset);

  /// A view of [length] bytes, valid until the next call into the module.
  Uint8List asTypedList(int length) =>
      Uint8List.sublistView(heap8, _address, _address + length);
}

/// Pointers to `uint16_t`.
extension Uint16Pointer on Pointer<Uint16> {
  /// The value at this address.
  int get value => readU16(_address);
  set value(int value) => writeU16(_address, value);

  /// A view of [length] values, valid until the next call into the module.
  Uint16List asTypedList(int length) =>
      Uint16List.sublistView(heap16, _address >>> 1, (_address >>> 1) + length);
}

/// Pointers to `int32_t`.
extension Int32Pointer on Pointer<Int32> {
  /// The value at this address.
  int get value => readI32(_address);
  set value(int value) => writeI32(_address, value);
}

/// Pointers to `uint32_t`.
extension Uint32Pointer on Pointer<Uint32> {
  /// The value at this address.
  int get value => readU32(_address);
  set value(int value) => writeU32(_address, value);

  /// The [index]th value from this address.
  int operator [](int index) => readU32(_address + index * 4);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeU32(_address + index * 4, value);

  /// The address [offset] values further.
  Pointer<Uint32> operator +(int offset) => Pointer._(_address + offset * 4);

  /// A view of [length] values, valid until the next call into the module.
  Uint32List asTypedList(int length) =>
      Uint32List.sublistView(heap32, _address >>> 2, (_address >>> 2) + length);
}

/// Pointers to `uint64_t`. Values above 2^53 are rounded when compiled to
/// JavaScript (see [readU64]).
extension Uint64Pointer on Pointer<Uint64> {
  /// The value at this address.
  int get value => readU64(_address);
  set value(int value) => writeU64(_address, value);

  /// The [index]th value from this address.
  int operator [](int index) => readU64(_address + index * 8);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeU64(_address + index * 8, value);

  /// The address [offset] values further.
  Pointer<Uint64> operator +(int offset) => Pointer._(_address + offset * 8);
}

/// Pointers to `int`.
extension IntPointer on Pointer<Int> {
  /// The value at this address.
  int get value => readI32(_address);
  set value(int value) => writeI32(_address, value);

  /// The [index]th value from this address.
  int operator [](int index) => readI32(_address + index * 4);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeI32(_address + index * 4, value);
}

/// Pointers to `unsigned int`.
extension UnsignedIntPointer on Pointer<UnsignedInt> {
  /// The value at this address.
  int get value => readU32(_address);
  set value(int value) => writeU32(_address, value);

  /// The [index]th value from this address.
  int operator [](int index) => readU32(_address + index * 4);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeU32(_address + index * 4, value);

  /// The address [offset] values further.
  Pointer<UnsignedInt> operator +(int offset) =>
      Pointer._(_address + offset * 4);
}

/// Pointers to `size_t`.
extension SizePointer on Pointer<Size> {
  /// The value at this address.
  int get value => readU32(_address);
  set value(int value) => writeSize(_address, value);
}

/// Pointers to `float`.
extension FloatPointer on Pointer<Float> {
  /// The value at this address.
  double get value => readF32(_address);
  set value(double value) => writeF32(_address, value);
}

/// Pointers to `double`.
extension DoublePointer on Pointer<Double> {
  /// The value at this address.
  double get value => readF64(_address);
  set value(double value) => writeF64(_address, value);
}

/// A fixed-size array inside a struct.
extension type const Array<T>._(int _address) {
  /// The array at [address].
  const Array.fromAddress(int address) : this._(address);

  /// Where the array is.
  int get address => _address;
}

/// Arrays of `uint16_t`.
extension Uint16Array on Array<Uint16> {
  /// The [index]th element.
  int operator [](int index) => readU16(_address + index * 2);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeU16(_address + index * 2, value);
}

/// Arrays of `uint64_t`; see [Uint64Pointer] about large values.
extension Uint64Array on Array<Uint64> {
  /// The [index]th element.
  int operator [](int index) => readU64(_address + index * 8);

  /// Writes the [index]th value.
  void operator []=(int index, int value) =>
      writeU64(_address + index * 8, value);
}

// ---------------------------------------------------------------------------
// Allocation (package:ffi)
// ---------------------------------------------------------------------------

/// Allocates module memory.
abstract class Allocator {
  /// Allocates [byteCount] bytes.
  Pointer<T> allocate<T>(int byteCount);

  /// Frees a pointer from [allocate].
  void free(Pointer<Object?> pointer);
}

/// `allocator<Uint32>(4)`.
extension AllocatorAlloc on Allocator {
  /// Allocates [count] values of type [T].
  Pointer<T> call<T>([int count = 1]) => allocate(sizeOf<T>() * count);
}

/// Allocates without clearing the memory.
final class MallocAllocator implements Allocator {
  const MallocAllocator._();

  @override
  Pointer<T> allocate<T>(int byteCount) => Pointer._(allocateMemory(byteCount));

  @override
  void free(Pointer<Object?> pointer) => freeMemory(pointer._address);

  /// Frees a pointer from this allocator; for [NativeFinalizer].
  Pointer<NativeFinalizerFunction> get nativeFree =>
      Native.addressOf(freeMemory);
}

/// Allocates zeroed memory.
final class CallocAllocator implements Allocator {
  const CallocAllocator._();

  @override
  Pointer<T> allocate<T>(int byteCount) {
    final address = allocateMemory(byteCount);
    heap8.fillRange(address, address + byteCount, 0);
    return Pointer._(address);
  }

  @override
  void free(Pointer<Object?> pointer) => freeMemory(pointer._address);
}

/// The allocator that does not clear memory.
const malloc = MallocAllocator._();

/// The allocator that clears memory.
const calloc = CallocAllocator._();

/// Frees everything allocated from it at once; see [using].
final class Arena implements Allocator {
  /// Allocates from [_allocator].
  Arena([this._allocator = calloc]);

  final Allocator _allocator;
  final _pointers = <int>[];

  @override
  Pointer<T> allocate<T>(int byteCount) {
    final pointer = _allocator.allocate<T>(byteCount);
    _pointers.add(pointer._address);
    return pointer;
  }

  /// Does nothing: the arena frees its memory in [releaseAll].
  @override
  void free(Pointer<Object?> pointer) {}

  /// Frees everything this arena allocated.
  void releaseAll() {
    for (final address in _pointers) {
      _allocator.free(Pointer._(address));
    }
    _pointers.clear();
  }
}

/// Runs [action] with an arena that is released when it returns.
R using<R>(R Function(Arena arena) action) {
  final arena = Arena();
  try {
    return action(arena);
  } finally {
    arena.releaseAll();
  }
}

/// The contents of a NUL-terminated UTF-8 string.
abstract final class Utf8 extends NativeType {}

/// Pointers to NUL-terminated UTF-8 strings.
extension Utf8Pointer on Pointer<Utf8> {
  /// Decodes the string, up to its NUL.
  String toDartString() {
    final end = heap8.indexOf(0, _address);
    return utf8.decode(Uint8List.sublistView(heap8, _address, end));
  }
}

/// Copies a string into the module.
extension StringUtf8Pointer on String {
  /// This string as NUL-terminated UTF-8, allocated with [allocator].
  Pointer<Utf8> toNativeUtf8({Allocator allocator = malloc}) {
    final units = utf8.encode(this);
    final result = allocator.allocate<Uint8>(units.length + 1);
    result.asTypedList(units.length + 1)
      ..setAll(0, units)
      ..[units.length] = 0;
    return result.cast();
  }
}

// ---------------------------------------------------------------------------
// Functions
// ---------------------------------------------------------------------------

/// Functions named by [Native.addressOf]. They are only ever called from
/// Dart, by a [NativeFinalizer], so they need no slot in the module's table.
final _functions = <Function>[];

/// Addresses of functions.
abstract final class Native {
  /// An address for the binding [native], for a [NativeFinalizer] only: the
  /// module itself cannot call it.
  static Pointer<T> addressOf<T extends NativeType>(Function native) {
    var index = _functions.indexOf(native);
    if (index < 0) {
      index = _functions.length;
      _functions.add(native);
    }
    return Pointer._(index + 1);
  }
}

/// Calls a native function with a token when an object is garbage collected.
///
/// Built on [Finalizer]: unlike on native platforms, nothing runs when the
/// page goes away, which takes the module's memory with it.
final class NativeFinalizer {
  /// Creates a finalizer that calls [callback], from [Native.addressOf].
  NativeFinalizer(Pointer<NativeFinalizerFunction> callback)
    : _finalizer = Finalizer(
        _functions[callback._address - 1] as void Function(int),
      );

  final Finalizer<int> _finalizer;

  /// Calls the callback with [token] once [value] is unreachable.
  void attach(
    Finalizable value,
    Pointer<Void> token, {
    Object? detach,
    int? externalSize,
  }) => _finalizer.attach(value, token._address, detach: detach);

  /// Undoes the [attach] calls made with [detach].
  void detach(Object detach) => _finalizer.detach(detach);
}

/// How to expose a Dart function of one C type to the module: the number of
/// `i32` parameters, whether it returns an `i32`, and the wrapper that
/// converts the arguments.
typedef CallbackAdapter = ({
  int parameters,
  bool hasResult,
  JSFunction Function(Function callback, Object? exceptionalReturn) wrap,
});

/// Runs a callback made by the module. An error must not unwind through the
/// module's frames, which would leave it in an undefined state: it goes to
/// the current zone, and the caller gets [onError].
R runCallback<R>(R Function() callback, R onError) {
  markMemoryStale();
  try {
    return callback();
  } catch (error, stack) {
    Zone.current.handleUncaughtError(error, stack);
    return onError;
  }
}

/// A Dart function the module can call.
final class NativeCallable<T extends Function> {
  /// Exposes [callback], which must have the Dart type of the C type [T].
  NativeCallable.isolateLocal(Function callback, {Object? exceptionalReturn})
    : _slot = _add(callbackAdapters[T]!, callback, exceptionalReturn);

  static int _add(CallbackAdapter adapter, Function f, Object? onError) =>
      addToTable(
        adapter.wrap(f, onError),
        parameters: adapter.parameters,
        hasResult: adapter.hasResult,
      );

  int _slot;

  /// The function pointer for the module.
  Pointer<NativeFunction<T>> get nativeFunction {
    if (_slot == 0) throw StateError('NativeCallable is already closed.');
    return Pointer._(_slot);
  }

  /// Has no meaning on the web.
  bool keepIsolateAlive = true;

  /// Removes the function from the module.
  void close() {
    if (_slot == 0) return;
    removeFromTable(_slot);
    _slot = 0;
  }
}

/// Calls functions of the module by address.
extension NativeFunctionPointer<T extends Function>
    on Pointer<NativeFunction<T>> {
  /// The function as a Dart function of type [F].
  F asFunction<F extends Function>() =>
      functionAdapters[F]!(tableFunction(_address)) as F;
}
