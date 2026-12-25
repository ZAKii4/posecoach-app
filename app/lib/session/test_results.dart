/// E5: results of the functional tests over time, on the phone only (`tests.jsonl`). Numbers
/// only: no skeleton, no image, no name.
library;

import 'dart:io';

import '../coaching/chair_stand.dart';
import '../coaching/mobility.dart';
import 'json_lines.dart';

class TestResult {
  const TestResult.chairStand(
    this.date, {
    required int this.stands,
    this.armsUsed = false,
  }) : knee = null,
       shin = null,
       trunk = null;

  const TestResult.mobility(
    this.date, {
    required double this.knee,
    this.shin,
    this.trunk,
  }) : stands = null,
       armsUsed = false;

  /// Null for an interrupted test: fewer than 30 s cannot be compared with the others.
  static TestResult? ofChairStand(ChairStandResult r, DateTime date) =>
      r.finished
      ? TestResult.chairStand(date, stands: r.stands, armsUsed: r.armsUsed)
      : null;

  static TestResult? ofMobility(Mobility? m, DateTime date) => m == null
      ? null
      : TestResult.mobility(date, knee: m.knee, shin: m.shin, trunk: m.trunk);

  factory TestResult.fromJson(Map<String, dynamic> j) {
    final date = DateTime.parse(j['date'] as String);
    return switch (j['test']) {
      'chair_stand' => TestResult.chairStand(
        date,
        stands: j['stands'] as int,
        armsUsed: j['arms_used'] as bool? ?? false,
      ),
      'mobility' => TestResult.mobility(
        date,
        knee: (j['knee'] as num).toDouble(),
        shin: (j['shin'] as num?)?.toDouble(),
        trunk: (j['trunk'] as num?)?.toDouble(),
      ),
      final other => throw FormatException('unknown test: $other'),
    };
  }

  final DateTime date;
  final int? stands;
  final bool armsUsed;

  /// Degrees, at the deepest squat.
  final double? knee, shin, trunk;

  bool get isChairStand => stands != null;

  /// Protocol of the chair stand test: 0 when the arms helped.
  int? get score => stands == null
      ? null
      : armsUsed
      ? 0
      : stands;

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'test': isChairStand ? 'chair_stand' : 'mobility',
    if (isChairStand) ...{
      'stands': stands,
      'arms_used': armsUsed,
    } else ...{
      'knee': knee,
      'shin': shin,
      'trunk': trunk,
    },
  };
}

abstract class TestResultStore {
  Future<List<TestResult>> load();
  Future<void> add(TestResult result);
  Future<bool> remove(TestResult result);
}

class FileTestResultStore implements TestResultStore {
  FileTestResultStore(File file)
    : _lines = JsonLines(
        file,
        encode: (r) => r.toJson(),
        decode: TestResult.fromJson,
      );

  final JsonLines<TestResult> _lines;

  @override
  Future<List<TestResult>> load() => _lines.load();
  @override
  Future<void> add(TestResult result) => _lines.add(result);
  @override
  Future<bool> remove(TestResult result) => _lines.remove(result);
}

/// One followed number: its name, how to read it, and whether a small change means anything.
enum TestMetric {
  stands('Levers en 30 s', ''),
  knee('Genou', '°'),
  shin('Tibia', '°'),
  trunk('Buste', '°');

  const TestMetric(this.label, this.unit);
  final String label, unit;

  double? of(TestResult r) => switch (this) {
    TestMetric.stands => r.score?.toDouble(),
    TestMetric.knee => r.knee,
    TestMetric.shin => r.shin,
    TestMetric.trunk => r.trunk,
  };
}

/// The measured values of [metric], oldest first; a missing value is left out, never 0.
List<(DateTime, double)> testSeries(
  List<TestResult> results,
  TestMetric metric,
) {
  final sorted = [...results]..sort((a, b) => a.date.compareTo(b.date));
  return [
    for (final r in sorted)
      if (metric.of(r) case final v?) (r.date, v),
  ];
}

/// The last value against the one before, in words. An angle change below [stableDeg] is
/// within what the camera can tell: it is called stable, not progress.
String changeText(
  List<(DateTime, double)> series,
  TestMetric metric,
  double stableDeg,
) {
  if (series.length < 2) return 'Première mesure : point de départ.';
  final delta = series.last.$2 - series[series.length - 2].$2;
  final n = delta.abs().round();
  if (metric == TestMetric.stands) {
    if (n == 0) return 'Comme la dernière fois.';
    return '$n lever${n > 1 ? 's' : ''} de ${delta > 0 ? 'plus' : 'moins'} que la dernière fois.';
  }
  if (delta.abs() < stableDeg) {
    return 'Stable : l’écart ($n°) est sous la précision de la mesure '
        '(${stableDeg.round()}°).';
  }
  return switch (metric) {
    TestMetric.knee =>
      '$n° plus ${delta < 0 ? 'profond' : 'haut'} que la dernière fois.',
    TestMetric.shin =>
      'Tibia $n° ${delta > 0 ? 'plus' : 'moins'} incliné que la dernière fois.',
    _ =>
      'Buste $n° ${delta > 0 ? 'plus' : 'moins'} penché que la dernière fois.',
  };
}
