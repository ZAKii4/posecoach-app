// R1 (D6): Mahalanobis atypical repetition detector tests (mirror of tests/test_anomaly.py).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/anomaly.dart';
import 'package:posecoach/core/thresholds.dart';

final _thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

void main() {
  test('needs minimum reference then flags atypical reps and driver', () {
    final d = AnomalyDetector(_thresholds);
    expect(d.update(114, 1.00, 0.80), isNull);
    expect(d.update(116, 1.05, 0.82), isNull);
    expect(d.update(115, 0.98, 0.78), isNull);

    final normal = d.update(115.5, 1.02, 0.81)!;
    expect(normal.atypical, isFalse);
    expect(normal.distance, lessThan(1.0));

    final shallow = d.update(75, 1.00, 0.80)!;
    expect(shallow.atypical, isTrue);
    expect(shallow.driver, 'amplitude');

    final slow = d.update(115, 2.20, 0.80)!;
    expect(slow.atypical, isTrue);
    expect(slow.driver, 'descent');
  });

  test('non-finite inputs return null', () {
    final d = AnomalyDetector(_thresholds);
    expect(d.update(double.nan, 1.0, 0.8), isNull);
    expect(d.update(110, 1.0, double.infinity), isNull);
  });
}
