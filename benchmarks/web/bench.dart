// The page side of `mise run bench:web`: runs one task in one fresh browser
// and posts the result to bin/web_bench.dart. Not meant to be opened by hand.
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:ghostty_dart_benchmarks/src/dart_engines.dart';
import 'package:ghostty_dart_benchmarks/src/web/ghostty_wasm.dart';
import 'package:ghostty_dart_benchmarks/src/workloads.dart';
import 'package:xterm/core.dart' as x;

@JS('location.search')
external String get _query;

@JS('crossOriginIsolated')
external bool get _isolated;

@JS()
extension type _Response._(JSObject _) implements JSObject {
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _RequestInit._(JSObject _) implements JSObject {
  external factory _RequestInit({String method, JSAny body});
}

@JS('fetch')
external JSPromise<JSObject> _post(String url, _RequestInit init);

Future<void> _send(String path, JSAny body) =>
    _post(path, _RequestInit(method: 'POST', body: body)).toDart;

/// The bytes behind [url], as a list that wraps a JavaScript array: what a
/// WebSocket or `fetch` hands to an app.
Future<Uint8List> _bytes(String url) async {
  final response = _Response._(await fetch(url).toDart);
  return (await response.arrayBuffer().toDart).toDart.asUint8List();
}

Future<void> main() async {
  final options = Uri.splitQueryString(_query.substring(1));
  try {
    final result = switch (options['task']) {
      'throughput' => await _throughput(options),
      'frames' => await _frames(options),
      'load' => await _load(options),
      final other => throw ArgumentError.value(other, 'task'),
    };
    await _send('/result', jsonEncode({...result, 'isolated': _isolated}).toJS);
  } catch (error, stack) {
    await _send('/result', jsonEncode({'error': '$error\n$stack'}).toJS);
  }
}

List<Uint8List> _chunks(Uint8List data, int size) => [
  for (var i = 0; i < data.length; i += size)
    Uint8List.sublistView(
      data,
      i,
      i + size > data.length ? data.length : i + size,
    ),
];

/// Times whole passes over one workload. `feed=heap` first moves the chunks
/// to lists created in Dart, which dart2wasm keeps outside JavaScript.
Future<Map<String, Object?>> _throughput(Map<String, String> o) async {
  final engine = o['engine']!;
  final runs = int.parse(o['runs']!);
  final warmup = int.parse(o['warmup']!);
  final data = await _bytes('/data/${o['workload']}');
  final wasm = engine.startsWith('ghostty')
      ? (await GhosttyWasm.load('/$engine.wasm')).$1
      : null;
  final results = <Map<String, Object?>>[];
  final memoryBefore = wasm?.memoryBytes;
  for (final size in o['chunks']!.split(',').map(int.parse)) {
    var chunks = _chunks(data, size);
    if (o['feed'] == 'heap') {
      chunks = [for (final c in chunks) Uint8List.fromList(c)];
    }
    final times = <int>[];
    for (var run = 0; run < warmup + runs; run++) {
      final last = run == warmup + runs - 1;
      if (wasm != null) {
        final terminal = WasmTerminal(wasm);
        final watch = Stopwatch()..start();
        for (final c in chunks) {
          terminal.write(c);
        }
        times.add(watch.elapsedMicroseconds);
        if (last) {
          await _send('/screen/$size', terminal.formatVt().toJS);
        }
        terminal.dispose();
      } else {
        final Engine terminal = engine == 'xterm'
            ? XtermEngine()
            : Xterm2Engine();
        final watch = Stopwatch()..start();
        final sink = const Utf8Decoder(
          allowMalformed: true,
        ).startChunkedConversion(_EngineSink(terminal));
        chunks.forEach(sink.add);
        sink.close();
        times.add(watch.elapsedMicroseconds);
        if (last) {
          await _send('/screen/$size', jsonEncode(terminal.screen()).toJS);
        }
        terminal.dispose();
      }
    }
    results.add({
      'chunk': size,
      'first': times.first,
      'micros': times.sublist(warmup),
    });
  }
  return {
    'results': results,
    'memoryBefore': memoryBefore,
    'memoryAfter': wasm?.memoryBytes,
  };
}

final class _EngineSink implements Sink<String> {
  _EngineSink(this.engine);
  final Engine engine;
  @override
  void add(String data) {
    if (data.isNotEmpty) engine.writeString(data);
  }

  @override
  void close() {}
}

/// Three changed rows, like a prompt and a clock.
Uint8List _smallFrame(int i) => utf8.encode(
  '\x1b[10;1Hframe $i \x1b[32mok\x1b[0m\x1b[K'
  '\x1b[11;1H\x1b[1;34m${'ab' * 20}\x1b[0m $i\x1b[K'
  '\x1b[50;1H\x1b[7m status ${i % 60}\x1b[0m\x1b[K',
);

/// Times what one frame costs besides painting: feed the output, update the
/// render state, read every changed cell. Per phase, in microseconds.
Future<Map<String, Object?>> _frames(Map<String, String> o) async {
  final engine = o['engine']!;
  final full = o['size'] == 'full';
  final frames = int.parse(o['frames']!);
  final warmup = frames ~/ 4;
  final data = await _bytes('/data/sgr');
  // A full frame is more output than a screen holds: every row is new.
  final outputs = [
    for (var i = 0; i < 64; i++)
      full
          ? Uint8List.sublistView(data, i * 16384, (i + 1) * 16384)
          : _smallFrame(i),
  ];
  final phases = {'write': 0, 'update': 0, 'read': 0};
  final watch = Stopwatch()..start();
  var checksum = 0;
  var rows = 0;

  void phase(String name, bool timed, void Function() body) {
    final start = watch.elapsedMicroseconds;
    body();
    if (timed) {
      phases[name] = phases[name]! + watch.elapsedMicroseconds - start;
    }
  }

  if (engine.startsWith('ghostty')) {
    final (wasm, compile: _, instantiate: _) = await GhosttyWasm.load(
      '/$engine.wasm',
    );
    final terminal = WasmTerminal(wasm)
      ..write(Uint8List.sublistView(data, 0, 1 << 20));
    final state = WasmRenderState(wasm);
    final read = CellRead.values.byName(o['mode']!);
    for (var i = -warmup; i < frames; i++) {
      final timed = i >= 0;
      final output = outputs[i & 63];
      phase('write', timed, () => terminal.write(output));
      phase('update', timed, () => state.update(terminal));
      phase('read', timed, () {
        final (n, sum) = state.readDirtyRows(read);
        if (timed) rows += n;
        checksum ^= sum;
        state.clean();
      });
    }
  } else {
    // xterm has no dirty rows: its painter reads the whole viewport.
    final terminal = x.Terminal(maxLines: benchScrollback + benchRows)
      ..resize(benchCols, benchRows)
      ..write(utf8.decode(data.sublist(0, 1 << 20), allowMalformed: true));
    for (var i = -warmup; i < frames; i++) {
      final timed = i >= 0;
      final output = outputs[i & 63];
      phase('write', timed, () {
        terminal.write(utf8.decode(output, allowMalformed: true));
      });
      phase('read', timed, () {
        final buffer = terminal.buffer;
        var sum = 0;
        for (var y = 0; y < benchRows; y++) {
          final line = buffer.lines[buffer.scrollBack + y];
          for (var c = 0; c < benchCols; c++) {
            sum =
                sum * 31 +
                    line.getCodePoint(c) +
                    line.getForeground(c) +
                    line.getBackground(c) +
                    line.getAttributes(c) +
                    line.getWidth(c) &
                0xFFFFFF;
          }
        }
        if (timed) rows += benchRows;
        checksum ^= sum;
      });
    }
  }
  return {
    'frames': frames,
    'rowsPerFrame': rows / frames,
    'checksum': checksum,
    for (final MapEntry(:key, :value) in phases.entries) key: value / frames,
  };
}

/// Start-up, idle memory and callbacks.
Future<Map<String, Object?>> _load(Map<String, String> o) async {
  final (wasm, :compile, :instantiate) = await GhosttyWasm.load(
    '/${o['engine']}.wasm',
  );
  final empty = wasm.memoryBytes;
  final watch = Stopwatch()..start();
  final terminal = WasmTerminal(wasm);
  final create = watch.elapsedMicroseconds / 1000;

  // A program asks for the cursor position (DSR 6): the terminal answers
  // through the callback, synchronously, inside `vt_write`.
  final replies = <String>[];
  terminal
    ..onWritePty((reply) => replies.add(latin1.decode(reply)))
    ..write(ascii.encode('\x1b[2J\x1b[3;7H\x1b[6n'));
  final reply = replies.join();
  const queries = 20000;
  final query = ascii.encode('\x1b[6n' * 100);
  watch.reset();
  for (var i = 0; i < queries ~/ 100; i++) {
    terminal.write(query);
  }
  final callbackMicros = watch.elapsedMicroseconds / queries;
  return {
    'compile': compile,
    'instantiate': instantiate,
    'create': create,
    'memoryEmpty': empty,
    'memoryTerminal': wasm.memoryBytes,
    'reply': reply,
    'replies': replies.length - 1,
    'callbackMicros': callbackMicros,
  };
}
