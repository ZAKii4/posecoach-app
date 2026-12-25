import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/rep_quality.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  test('resample keeps the ends and the length', () {
    expect(resample([0, 10, 20], 5), [0, 5, 10, 15, 20]);
    expect(resample([7], 3), [7, 7, 7]);
  });

  test('regularity scores match Python, case by case (1e-6)', () {
    final monitor = RepQualityMonitor(thresholds);
    for (final c in fixture['rep_quality'] as List) {
      final curve = [for (final v in c['curve'] as List) (v as num).toDouble()];
      final result = monitor.updateCurve(curve);
      if (c['score'] == null) {
        expect(result, isNull);
      } else {
        expect(result!.score, closeTo(c['score'] as num, 1e-6));
        expect(result.distance, closeTo(c['distance'] as num, 1e-6));
      }
    }
  });
}
