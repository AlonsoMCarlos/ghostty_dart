import 'package:flutter_test/flutter_test.dart';
import 'package:ghostty_dart_widget_benchmarks/src/phone_report.dart';

PhoneRun _run({required int build, int frames = 2}) => PhoneRun(
  grid: '50 × 40',
  scenario: 'idle',
  subject: 'w',
  updates: 2,
  elapsed: const Duration(milliseconds: 40),
  writeTimes: const [500, 500],
  buildTimes: List.filled(frames, build),
  rasterTimes: List.filled(frames, 3000),
);

void main() {
  test('an update costs all its frames, however many the widget takes', () {
    expect(_run(build: 1000).uiPerUpdate, 1.5);
    expect(_run(build: 500, frames: 4).uiPerUpdate, 1.5);
    expect(_run(build: 500, frames: 4).rasterPerUpdate, 6);
    expect(_run(build: 1000).updatesPerSecond, 50);
  });

  test('averages are the median pass, p99 pools the passes', () {
    final report = phoneReport(
      [_run(build: 1000), _run(build: 9000), _run(build: 2000)],
      environment: {'Font': 'F'},
    );
    expect(report, contains('| Font | F |'));
    expect(report, contains('**50 × 40**'));
    expect(
      report,
      contains('| idle | w | 2.50 | 3.00 | 9.00 | 3.00 | 50 | 1.00 |'),
    );
  });
}
