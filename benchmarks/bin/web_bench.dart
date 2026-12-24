// Web feasibility benchmark: upstream's ghostty-vt.wasm driven from Dart, in a
// real browser, against xterm 4.0.0 and xterm2_core compiled for the web.
//
// Run from the repository root:  mise run bench:web
// Options (all `--key=value`): --browser=chrome,firefox,safari
//   --browser-path=<path> --size=<MiB> --runs=N --warmup=N --frames=N
//   --workloads=ascii,... --compilers=js,wasm --tasks=load,throughput,frames
//   --max-foreign-cpu=<cores> (Linux) --out=<file.json> (and .md)
//
// See README.md ("Web").

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ghostty_dart/ghostty_dart.dart' as g;
import 'package:ghostty_dart_benchmarks/src/dart_engines.dart';
import 'package:ghostty_dart_benchmarks/src/web/web_report.dart';
import 'package:ghostty_dart_benchmarks/src/workloads.dart';

final _root = Directory.fromUri(Platform.script.resolve('../..')).path;
final _build = Directory('$_root/benchmarks/build/web_bench');

/// The web engines: upstream's two modules and the pure-Dart terminals.
const _engines = ['ghostty', 'ghostty-small', 'xterm', 'xterm2_core'];

Future<void> main(List<String> args) async {
  final options = <String, String>{};
  for (final arg in args) {
    final match = RegExp(r'^--([a-z-]+)=(.*)$').firstMatch(arg);
    if (match == null) {
      throw ArgumentError.value(arg, 'argument', 'expected --key=value');
    }
    options[match[1]!] = match[2]!;
  }
  List<String> list(String key, String all) => (options[key] ?? all).split(',');
  final compilers = list('compilers', 'js,wasm');
  final tasks = list('tasks', 'load,throughput,frames');
  final names = list('workloads', workloads.map((w) => w.name).join(','));
  final size = (double.parse(options['size'] ?? '4') * (1 << 20)).round();
  final runs = options['runs'] ?? '5';
  final warmup = options['warmup'] ?? '2';
  final frames = options['frames'] ?? '2000';
  final maxForeign = double.parse(options['max-foreign-cpu'] ?? '0.3');

  await _compile(compilers);
  final data = {
    for (final name in {...names, 'sgr'})
      name: workloadNamed(name).generate(size),
  };
  final server = await _Server.start(data);
  final name = options['browser'] ?? 'chrome';
  final path = options['browser-path'];
  final browser = switch (name) {
    'chrome' => _Chrome(path ?? _findChrome()),
    'firefox' => _Firefox(path ?? _findFirefox()),
    'safari' => _Safari(),
    _ => throw ArgumentError.value(name, 'browser'),
  };
  final results = <Map<String, Object?>>[];

  // Repeats what other processes disturbed. The limit does not look at the
  // result, so it cannot favour an engine.
  var disturbed = 0;
  Future<Map<String, Object?>> quiet(
    String label,
    Future<Map<String, Object?>> Function(_ForeignCpu load) body,
  ) async {
    for (var attempt = 1; ; attempt++) {
      final load = _ForeignCpu();
      final result = await body(load);
      final cores = load.cores;
      final ok = cores <= maxForeign;
      stderr.writeln(
        '$label: others ${cores.toStringAsFixed(2)} cores${ok ? '' : ', again'}',
      );
      if (ok) return {...result, 'foreignCpu': cores};
      disturbed++;
      if (attempt == 1000) throw StateError('the machine never got quiet');
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }

  Future<void> cell(Map<String, String> query) async {
    final result = await quiet(query.values.join(' '), (load) {
      server.screens.clear();
      return _run(browser, server, query, load);
    });
    results.add({...query, ...result});
  }

  if (tasks.contains('load')) {
    for (final compiler in compilers) {
      for (final engine in ['ghostty', 'ghostty-small']) {
        for (var i = 0; i < 5; i++) {
          await cell({'compiler': compiler, 'task': 'load', 'engine': engine});
        }
      }
    }
  }
  if (tasks.contains('throughput')) {
    for (final name in names) {
      late Uint8List nativeScreen;
      final native = await quiet('native $name', (load) async {
        load.start();
        final (:results, :screen) = _native(
          data[name]!,
          int.parse(runs),
          int.parse(warmup),
        );
        load.stop(const []);
        nativeScreen = screen;
        return {'results': results};
      });
      results.add({
        'compiler': 'native',
        'task': 'throughput',
        'engine': 'ghostty_dart',
        'workload': name,
        ...native,
      });
      final screens = {
        'xterm': _dartScreen(XtermEngine(), data[name]!),
        'xterm2_core': _dartScreen(Xterm2Engine(), data[name]!),
      };
      for (final compiler in compilers) {
        for (final (engine, feed) in [
          for (final e in _engines) (e, 'js'),
          // Only dart2wasm has a Dart heap apart from JavaScript's.
          if (compiler == 'wasm') ('ghostty', 'heap'),
        ]) {
          await cell({
            'compiler': compiler,
            'task': 'throughput',
            'engine': engine,
            'workload': name,
            'feed': feed,
            'chunks': '4096,65536',
            'runs': runs,
            'warmup': warmup,
          });
          // The same screen as on the Dart VM: for libghostty-vt every byte
          // of screen, scrollback and styles; for the others the text.
          final expected = screens[engine];
          final extra = [
            for (final screen in server.screens.values)
              if (expected == null)
                _extraLines(screen, nativeScreen)
              else
                latin1.decode(screen) == latin1.decode(expected) ? 0 : null,
          ];
          results.last['sameAsNative'] =
              extra.length == 2 && !extra.contains(null);
          results.last['extraLines'] = extra.firstOrNull;
        }
      }
    }
  }
  if (tasks.contains('frames')) {
    for (final compiler in compilers) {
      for (final size in ['small', 'full']) {
        for (final (engine, read) in [
          ('ghostty', 'view'),
          ('ghostty', 'copy'),
          ('xterm', '-'),
        ]) {
          await cell({
            'compiler': compiler,
            'task': 'frames',
            'engine': engine,
            'size': size,
            'mode': read,
            'frames': frames,
          });
        }
      }
    }
  }
  await server.close();
  if (browser case final _Safari safari) safari.quit();

  final report = {
    'date': DateTime.now().toUtc().toIso8601String(),
    'dart': Platform.version,
    'browser': await browser.version(),
    'libghosttyVt': g.libghosttyVtBuildInfo.version.toString(),
    'bytes': size,
    'modules': _moduleSizes(),
    'maxForeignCpu': maxForeign,
    'disturbed': disturbed,
    'results': results,
  };
  final markdown = webReport(report);
  if (options['out'] case final path?) {
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
    File(
      '${path.replaceFirst(RegExp(r'\.json$'), '')}.md',
    ).writeAsStringSync(markdown);
  }
  stdout.write(markdown);
  final broken = results.where(
    (r) => r['sameAsNative'] == false || r['error'] != null,
  );
  if (broken.isNotEmpty) {
    stderr.writeln('error: ${broken.length} cells failed or differ:');
    broken.forEach(stderr.writeln);
    exitCode = 1;
  }
}

/// How many more lines of old scrollback [screen] kept than [expected], or
/// `null` if a line that both kept differs.
///
/// The library drops old scrollback by whole pages of memory, and how many
/// lines fit in one depends on the platform (the system's page size, 32 or 64
/// bits). So the oldest lines may be missing on one side; every other byte
/// must be equal. Line 0 also carries the palette, so the oldest line of the
/// shorter history is compared by its end.
int? _extraLines(Uint8List screen, Uint8List expected) {
  final a = latin1.decode(screen).split('\r\n');
  final b = latin1.decode(expected).split('\r\n');
  final common = min(a.length, b.length);
  if (common < benchRows) return null;
  for (var i = 1; i < common; i++) {
    if (a[a.length - i] != b[b.length - i]) return null;
  }
  final (first, other) = a.length < b.length
      ? (a.first, b[b.length - common])
      : (b.first, a[a.length - common]);
  if (!first.endsWith(other) && !other.endsWith(first)) return null;
  return a.length - b.length;
}

/// The same loop on the Dart VM through FFI, as the reference.
({List<Map<String, Object?>> results, Uint8List screen}) _native(
  Uint8List data,
  int runs,
  int warmup,
) {
  final results = <Map<String, Object?>>[];
  late Uint8List screen;
  for (final size in [4096, 65536]) {
    final chunks = [
      for (var i = 0; i < data.length; i += size)
        Uint8List.sublistView(
          data,
          i,
          i + size > data.length ? data.length : i + size,
        ),
    ];
    final times = <int>[];
    for (var run = 0; run < warmup + runs; run++) {
      final terminal = g.VtTerminal(cols: benchCols, rows: benchRows)
        ..scrollbackMaxBytes = null
        ..scrollbackMaxLines = benchScrollback;
      final watch = Stopwatch()..start();
      chunks.forEach(terminal.write);
      times.add(watch.elapsedMicroseconds);
      if (run == 0) {
        screen = g.TerminalFormatter(
          terminal,
          format: g.TextFormat.vt,
        ).formatBytes();
      }
      terminal.dispose();
    }
    results.add({
      'chunk': size,
      'first': times.first,
      'micros': times.sublist(warmup),
    });
  }
  return (results: results, screen: screen);
}

Uint8List _dartScreen(Engine engine, Uint8List data) {
  engine.writeString(utf8.decode(data, allowMalformed: true));
  final screen = utf8.encode(jsonEncode(engine.screen()));
  engine.dispose();
  return screen;
}

/// Compiles web/bench.dart with the flags of a Flutter 3.50 release build
/// (flutter_tools `compiler_config.dart`: dart2js -O4, dart2wasm -O2).
Future<void> _compile(List<String> compilers) async {
  _build.createSync(recursive: true);
  for (final compiler in compilers) {
    final result = await Process.run(Platform.resolvedExecutable, [
      'compile',
      compiler,
      if (compiler == 'js') '-O4' else ...['-O2', '--strip-wasm'],
      '--minify',
      '--no-source-maps',
      '-o',
      '${_build.path}/bench.${compiler == 'js' ? 'js' : 'wasm'}',
      '$_root/benchmarks/web/bench.dart',
    ]);
    if (result.exitCode != 0) {
      stderr.writeln('${result.stdout}${result.stderr}');
      throw StateError('dart compile $compiler failed');
    }
  }
}

File _module(String engine) {
  final version = g.libghosttyVtBuildInfo.version;
  final suffix = engine == 'ghostty' ? '' : '-small';
  final file = File('$_root/.native-cache/ghostty-vt-$version$suffix.wasm');
  if (!file.existsSync()) {
    throw StateError('${file.path} is missing: run it as `mise run bench:web`');
  }
  return file;
}

Map<String, Object?> _moduleSizes() => {
  for (final engine in ['ghostty', 'ghostty-small'])
    engine: {
      'raw': _module(engine).lengthSync(),
      'gzip': gzip.encode(_module(engine).readAsBytesSync()).length,
    },
};

String _findChrome() {
  final home = Platform.environment['HOME'];
  final cache = Directory('$home/.cache/ms-playwright');
  final installed = [
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/usr/bin/google-chrome',
    '/usr/bin/chromium',
    if (cache.existsSync())
      for (final dir in cache.listSync()) '${dir.path}/chrome-linux64/chrome',
  ].where((p) => File(p).existsSync());
  return installed.firstOrNull ??
      (throw StateError('no Chrome found: pass --browser-path=<path>'));
}

String _findFirefox() {
  final installed = [
    '/Applications/Firefox.app/Contents/MacOS/firefox',
    '/usr/bin/firefox',
  ].where((p) => File(p).existsSync());
  return installed.firstOrNull ??
      (throw StateError('no Firefox found: pass --browser-path=<path>'));
}

/// Serves the page, the modules and the data, and receives the results.
final class _Server {
  _Server._(this._http, this._data) {
    _http.listen((request) => unawaited(_handle(request)));
  }

  static Future<_Server> start(Map<String, Uint8List> data) async =>
      _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), data);

  final HttpServer _http;
  final Map<String, Uint8List> _data;

  /// The screens the current page posted, by chunk size.
  final screens = <String, Uint8List>{};
  Completer<Map<String, Object?>> result = Completer();

  int get port => _http.port;

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    // Cross-origin isolation gives performance.now() 5 µs steps, not 100 µs.
    response.headers
      ..set('Cross-Origin-Opener-Policy', 'same-origin')
      ..set('Cross-Origin-Embedder-Policy', 'require-corp')
      ..set('Cache-Control', 'no-store');
    void send(String type, List<int> body) {
      response.headers.set('Content-Type', type);
      response.add(body);
    }

    switch (request.uri.pathSegments) {
      case ['js']:
        send('text/html', utf8.encode('<script src="/bench.js"></script>'));
      case ['wasm']:
        send(
          'text/html',
          utf8.encode(
            '<script type="module">'
            'import {compileStreaming} from "/bench.mjs";'
            'const app = await compileStreaming(fetch("/bench.wasm"));'
            '(await app.instantiate({})).invokeMain();'
            '</script>',
          ),
        );
      case ['bench.js' || 'bench.mjs']:
        send(
          'text/javascript',
          File('${_build.path}${request.uri.path}').readAsBytesSync(),
        );
      case ['bench.wasm']:
        send(
          'application/wasm',
          File('${_build.path}/bench.wasm').readAsBytesSync(),
        );
      case ['ghostty.wasm']:
        send('application/wasm', _module('ghostty').readAsBytesSync());
      case ['ghostty-small.wasm']:
        send('application/wasm', _module('ghostty-small').readAsBytesSync());
      case ['data', final name]:
        send('application/octet-stream', _data[name]!);
      case ['screen', final size]:
        screens[size] = await _body(request);
      case ['result']:
        result.complete(
          (jsonDecode(utf8.decode(await _body(request))) as Map).cast(),
        );
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  static Future<Uint8List> _body(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    await request.forEach(bytes.add);
    return bytes.takeBytes();
  }

  Future<void> close() => _http.close(force: true);
}

/// Opens the page for [query] in a new browser and waits for its result.
Future<Map<String, Object?>> _run(
  _Browser browser,
  _Server server,
  Map<String, String> query,
  _ForeignCpu load,
) async {
  server.result = Completer();
  final url = Uri.http(
    '127.0.0.1:${server.port}',
    '/${query['compiler']}',
    query,
  );
  load.start();
  await browser.open(url);
  try {
    final result = await server.result.future.timeout(
      const Duration(minutes: 5),
    );
    return result;
  } on TimeoutException {
    return {'error': 'timeout'};
  } finally {
    load.stop(browser.pids);
    await browser.close();
  }
}

/// Opens one page at a time, each in a fresh browser, so no JIT state or heap
/// is shared between cells.
abstract interface class _Browser {
  Future<String> version();
  Future<void> open(Uri url);

  /// The processes [open] started, for the load accounting.
  List<int> get pids;
  Future<void> close();
}

/// A browser that takes a profile directory and a URL on the command line.
abstract base class _CommandLineBrowser implements _Browser {
  _CommandLineBrowser(this._path);

  final String _path;
  Process? _process;
  Directory? _profile;

  List<String> _arguments(Directory profile, Uri url);

  @override
  List<int> get pids => [?_process?.pid];

  @override
  Future<String> version() async =>
      ((await Process.run(_path, ['--version'])).stdout as String).trim();

  @override
  Future<void> open(Uri url) async {
    final profile = _profile = Directory.systemTemp.createTempSync(
      'web_bench_',
    );
    final process = _process = await Process.start(
      _path,
      _arguments(profile, url),
    );
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
  }

  @override
  Future<void> close() async {
    _process?.kill();
    await _process?.exitCode;
    try {
      _profile?.deleteSync(recursive: true);
    } on FileSystemException {
      // A child process may still be writing; the OS cleans its temp dir.
    }
  }
}

final class _Chrome extends _CommandLineBrowser {
  _Chrome(super.path);

  @override
  List<String> _arguments(Directory profile, Uri url) => [
    '--headless=new',
    '--user-data-dir=${profile.path}',
    '--no-first-run',
    '--disable-extensions',
    '--disable-background-networking',
    '--disable-gpu',
    '$url',
  ];
}

final class _Firefox extends _CommandLineBrowser {
  _Firefox(super.path);

  @override
  List<String> _arguments(Directory profile, Uri url) {
    File('${profile.path}/user.js').writeAsStringSync(
      'user_pref("browser.aboutwelcome.enabled", false);\n'
      'user_pref("datareporting.policy.dataSubmissionEnabled", false);\n'
      'user_pref("app.update.enabled", false);\n',
    );
    return ['--headless', '--no-remote', '--profile', profile.path, '$url'];
  }
}

/// Safari has no headless mode and no profile option, so this drives it with
/// the WebDriver that ships with macOS, whose windows share nothing. It needs
/// "Allow remote automation" (`safaridriver --enable`).
final class _Safari implements _Browser {
  static const _port = 4517;
  static final _root = Uri.parse('http://127.0.0.1:$_port/session');

  final _client = HttpClient();
  Process? _driver;
  String? _session;

  @override
  List<int> get pids => const [];

  @override
  Future<String> version() async {
    final result = await Process.run('/usr/bin/defaults', [
      'read',
      '/Applications/Safari.app/Contents/Info',
      'CFBundleShortVersionString',
    ]);
    return 'Safari ${(result.stdout as String).trim()}';
  }

  Future<Map<String, Object?>> _call(
    String method,
    Uri url, [
    Object? body,
  ]) async {
    final request = await _client.openUrl(method, url);
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    if (response.statusCode != 200) throw StateError('safaridriver: $text');
    return (jsonDecode(text) as Map).cast();
  }

  @override
  Future<void> open(Uri url) async {
    if (_driver == null) {
      final driver = _driver = await Process.start('/usr/bin/safaridriver', [
        '-p',
        '$_port',
      ]);
      unawaited(driver.stdout.drain<void>());
      unawaited(driver.stderr.drain<void>());
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    final created = await _call('POST', _root, {
      'capabilities': {
        'alwaysMatch': {'browserName': 'safari'},
      },
    });
    _session = (created['value']! as Map)['sessionId'] as String;
    await _call('POST', Uri.parse('$_root/$_session/url'), {'url': '$url'});
  }

  @override
  Future<void> close() async {
    await _call('DELETE', Uri.parse('$_root/$_session'));
  }

  /// Ends the driver after the last page.
  void quit() {
    _driver?.kill();
    _client.close(force: true);
  }
}

/// The CPU other processes use while something is measured, in cores: the
/// machine's total minus this process and the browser's process tree. Always
/// 0 off Linux.
final class _ForeignCpu {
  final _watch = Stopwatch();
  int _before = 0;

  /// The result, after [stop].
  double cores = 0;

  void start() {
    if (!Platform.isLinux) return;
    _before = _machine() - _tree({pid}, children: false);
    _watch
      ..reset()
      ..start();
  }

  /// Ends the measurement; [roots] are the processes to leave out, with all
  /// their descendants.
  void stop(List<int> roots) {
    if (!Platform.isLinux) return;
    final own = _tree({pid}, children: false);
    final browser = roots.isEmpty ? 0 : _tree({...roots}, children: true);
    // Ticks of 10 ms (USER_HZ is 100 on every Linux architecture Dart has).
    final ticks = _machine() - own - browser - _before;
    // A page that ends in 0.4 s is too short a window: the kernel's work for
    // the browser's own start-up would already count as half a core.
    cores = ticks * 10000 / max(_watch.elapsedMicroseconds, 1000000);
  }

  static int _machine() {
    // cpu user nice system idle iowait irq softirq steal ...
    final f = File('/proc/stat').readAsLinesSync().first.split(RegExp(' +'));
    return [1, 2, 3, 6, 7].fold(0, (sum, i) => sum + int.parse(f[i]));
  }

  /// Ticks used by [pids] and, with [children], by their live descendants
  /// and the exited children each of them waited for.
  static int _tree(Set<int> pids, {required bool children}) {
    var total = 0;
    final stats = <int, List<String>>{};
    for (final dir in Directory('/proc').listSync()) {
      final id = int.tryParse(dir.uri.pathSegments.lastWhere((s) => s != ''));
      if (id == null || !children && !pids.contains(id)) continue;
      try {
        final text = File('/proc/$id/stat').readAsStringSync();
        // The name is in parentheses and may hold spaces.
        stats[id] = text.substring(text.lastIndexOf(')') + 2).split(' ');
      } on FileSystemException {
        continue; // it exited
      }
    }
    final tree = {...pids};
    for (var grew = children; grew;) {
      grew = false;
      for (final MapEntry(:key, :value) in stats.entries) {
        if (tree.contains(int.parse(value[1])) && tree.add(key)) grew = true;
      }
    }
    for (final id in tree) {
      final f = stats[id];
      if (f == null) continue;
      for (var i = 11; i <= (children ? 14 : 12); i++) {
        total += int.parse(f[i]);
      }
    }
    return total;
  }
}
