/// The report of the phone benchmark (`phone_main.dart`).
library;

import 'report.dart';

/// One run: a scenario on a widget and grid, in one pass. Times are in
/// microseconds.
final class PhoneRun {
  /// Holds what a run measured.
  const PhoneRun({
    required this.grid,
    required this.scenario,
    required this.subject,
    required this.updates,
    required this.elapsed,
    required this.writeTimes,
    required this.buildTimes,
    required this.rasterTimes,
  });

  /// The grid's label.
  final String grid;

  /// Scenario label (see `Scenario.label`).
  final String scenario;

  /// Widget name.
  final String subject;

  /// Screen updates written.
  final int updates;

  /// How long the run took.
  final Duration elapsed;

  /// The synchronous write of each update.
  final List<int> writeTimes;

  /// UI-thread time of each frame.
  final List<int> buildTimes;

  /// Raster-thread time of each frame.
  final List<int> rasterTimes;

  /// UI-thread milliseconds per update: writes and frames.
  double get uiPerUpdate =>
      (_sum(writeTimes) + _sum(buildTimes)) / 1000 / updates;

  /// Raster-thread milliseconds per update.
  double get rasterPerUpdate => _sum(rasterTimes) / 1000 / updates;

  /// Updates shown per second.
  double get updatesPerSecond =>
      updates * Duration.microsecondsPerSecond / elapsed.inMicroseconds;

  static int _sum(List<int> values) => values.fold(0, (a, b) => a + b);
}

/// One Markdown table per grid: averages are the median of the passes, p99
/// pools the frames of all of them.
String phoneReport(
  List<PhoneRun> runs, {
  required Map<String, String> environment,
}) {
  final out = StringBuffer('| | |\n|---|---|\n');
  environment.forEach((key, value) => out.writeln('| $key | $value |'));
  final grids = <String, Map<(String, String), List<PhoneRun>>>{};
  for (final run in runs) {
    ((grids[run.grid] ??= {})[(run.scenario, run.subject)] ??= []).add(run);
  }
  grids.forEach((grid, pairs) {
    out
      ..writeln()
      ..writeln('**$grid**')
      ..writeln()
      ..writeln(
        '| Scenario | Widget | UI per update | Raster per update '
        '| UI p99 | Raster p99 | Updates/s | Frames per update |',
      )
      ..writeln('|---|---|---:|---:|---:|---:|---:|---:|');
    pairs.forEach((pair, passes) {
      String mid(double Function(PhoneRun) of, [int digits = 2]) =>
          median([for (final run in passes) of(run)]).toStringAsFixed(digits);
      String p99(List<int> Function(PhoneRun) of) => Stats.of([
        for (final run in passes) ...of(run),
      ]).p99.toStringAsFixed(2);
      out.writeln(
        '| ${pair.$1} | ${pair.$2} | ${mid((r) => r.uiPerUpdate)} '
        '| ${mid((r) => r.rasterPerUpdate)} | ${p99((r) => r.buildTimes)} '
        '| ${p99((r) => r.rasterTimes)} '
        '| ${mid((r) => r.updatesPerSecond, 0)} '
        '| ${mid((r) => r.buildTimes.length / r.updates)} |',
      );
    });
  });
  return '$out';
}
