import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_widget_benchmarks/src/proc_stats.dart';

void main() {
  test('the machine CPU time is work only: no idle, I/O wait or stolen '
      'time', () {
    // user nice system idle iowait irq softirq steal guest guest_nice
    expect(
      machineCpu('cpu  100 20 30 9000 400 5 6 700 80 9\ncpu0 1 1 1 1 1 1 1\n'),
      (100 + 20 + 30 + 5 + 6) * 10000,
    );
    expect(() => machineCpu('intr 1 2 3'), throwsFormatException);
  });

  test("this process's own work is not foreign, a child's is", () async {
    // Compares two readings of the same machine instead of absolute values:
    // the test runner may be busy with other suites.
    final child = await Process.start('sh', ['-c', 'while :; do :; done']);
    addTearDown(child.kill);
    final before = _childCpu(child.pid);
    final foreign = ForeignCpu()..start();
    final elapsed = Stopwatch()..start();
    final own = processCpu();
    while (elapsed.elapsedMilliseconds < 500) {}
    final ownCores = (processCpu() - own) / elapsed.elapsedMicroseconds;
    final cores = foreign.cores();
    final childCores =
        (_childCpu(child.pid) - before) / elapsed.elapsedMicroseconds;

    expect(ownCores, greaterThan(0.1));
    expect(childCores, greaterThan(0.1));
    // Clock ticks are 10 ms: 0.1 cores is five of them.
    expect(cores, greaterThan(childCores - 0.1));
    expect(cores, lessThan(Platform.numberOfProcessors - ownCores + 0.2));
  }, testOn: 'linux');
}

/// User and system time of [pid] in microseconds.
int _childCpu(int pid) {
  final stat = File('/proc/$pid/stat').readAsStringSync();
  final fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
  return (int.parse(fields[11]) + int.parse(fields[12])) * 10000;
}
