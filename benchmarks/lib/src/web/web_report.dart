/// Markdown tables of a web benchmark run.
library;

/// Renders the JSON [report] of `bin/web_bench.dart`.
String webReport(Map<String, Object?> report) {
  final out = StringBuffer();
  final results = (report['results']! as List).cast<Map<String, Object?>>();
  final bytes = report['bytes']! as int;
  Iterable<Map<String, Object?>> of(String task) =>
      results.where((r) => r['task'] == task && r['error'] == null);

  out
    ..writeln('- ${report['browser']}, Dart ${report['dart']}')
    ..writeln('- libghostty-vt ${report['libghosttyVt']}')
    ..writeln('- modules: ${report['modules']}')
    ..writeln(
      '- others used at most ${report['maxForeignCpu']} cores; '
      '${report['disturbed']} disturbed cells were repeated',
    );

  final load = of('load').toList();
  if (load.isNotEmpty) {
    out
      ..writeln('\n### Start-up\n')
      ..writeln(
        '| Module | Compiler | Compile (ms) | Instantiate (ms) | '
        'First terminal (ms) | Memory, empty / one terminal (KiB) | '
        'Callback (µs) |',
      )
      ..writeln('|---|---|---:|---:|---:|---:|---:|');
    for (final group in _groups(load, ['engine', 'compiler'])) {
      num m(String key) => _median([for (final r in group) r[key]! as num]);
      final first = group.first;
      out.writeln(
        '| ${first['engine']} | ${first['compiler']} '
        '| ${m('compile').toStringAsFixed(1)} '
        '| ${m('instantiate').toStringAsFixed(1)} '
        '| ${m('create').toStringAsFixed(1)} '
        '| ${m('memoryEmpty') ~/ 1024} / ${m('memoryTerminal') ~/ 1024} '
        '| ${m('callbackMicros').toStringAsFixed(2)} |',
      );
    }
  }

  final throughput = of('throughput').toList();
  if (throughput.isNotEmpty) {
    out
      ..writeln('\n### Throughput (MB/s, median)\n')
      ..writeln(
        '| Workload | Chunk | Compiler | Engine | MB/s | first pass | '
        'same screen as native |',
      )
      ..writeln('|---|---:|---|---|---:|---:|---|');
    for (final r in throughput) {
      for (final c in (r['results']! as List).cast<Map<String, Object?>>()) {
        final median = _median((c['micros']! as List).cast<num>());
        out.writeln(
          '| ${r['workload']} | ${(c['chunk']! as int) ~/ 1024} KiB '
          '| ${r['compiler']} '
          '| ${r['engine']}${r['feed'] == 'heap' ? ' (Dart heap)' : ''} '
          '| ${(bytes / median).toStringAsFixed(1)} '
          '| ${(bytes / (c['first']! as num)).toStringAsFixed(1)} '
          '| ${_sameScreen(r)} |',
        );
      }
    }
  }

  final frames = of('frames').toList();
  if (frames.isNotEmpty) {
    out
      ..writeln('\n### One frame without painting (µs, mean)\n')
      ..writeln(
        '| Frame | Compiler | Engine | Rows | Write | Update | Read | Total |',
      )
      ..writeln('|---|---|---|---:|---:|---:|---:|---:|');
    for (final r in frames) {
      final phases = [
        for (final k in ['write', 'update', 'read']) r[k]! as num,
      ];
      out.writeln(
        '| ${r['size']} | ${r['compiler']} '
        '| ${r['engine']} (${r['mode']}) '
        '| ${(r['rowsPerFrame']! as num).toStringAsFixed(1)} '
        '| ${phases.map((p) => p.toStringAsFixed(1)).join(' | ')} '
        '| ${phases.reduce((a, b) => a + b).toStringAsFixed(1)} |',
      );
    }
  }
  return out.toString();
}

List<List<Map<String, Object?>>> _groups(
  List<Map<String, Object?>> rows,
  List<String> keys,
) {
  final groups = <String, List<Map<String, Object?>>>{};
  for (final row in rows) {
    groups
        .putIfAbsent([for (final k in keys) row[k]].join('\x00'), () => [])
        .add(row);
  }
  return groups.values.toList();
}

num _median(List<num> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

/// `yes`, `no`, or `yes, +153 lines` when both kept a different amount of old
/// scrollback (see `web_bench.dart`).
String _sameScreen(Map<String, Object?> result) =>
    switch ((result['sameAsNative'], result['extraLines'])) {
      (null, _) => '-',
      (false, _) => 'no',
      (_, final int extra) when extra != 0 =>
        'yes, ${extra > 0 ? '+' : ''}$extra lines',
      _ => 'yes',
    };
