// R6 (D3): Jacobian angle uncertainty tests (mirror of tests/test_uncertainty.py).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/core/uncertainty.dart';

final _thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

PoseFrame _frame(
  (double, double, double) a,
  (double, double, double) b,
  (double, double, double) c,
) {
  final pts = List<Landmark>.filled(33, const Landmark(0.5, 0.5, 0, 0));
  pts[23] = Landmark(a.$1, a.$2, 0, a.$3);
  pts[25] = Landmark(b.$1, b.$2, 0, b.$3);
  pts[27] = Landmark(c.$1, c.$2, 0, c.$3);
  return PoseFrame(0, pts, 480, 640);
}

void main() {
  test('lower visibility or shorter bones increase uncertainty', () {
    final hi = _frame((0.40, 0.45, 0.95), (0.55, 0.65, 0.95), (
      0.45,
      0.85,
      0.95,
    ));
    final lo = _frame((0.40, 0.45, 0.55), (0.55, 0.65, 0.55), (
      0.45,
      0.85,
      0.55,
    ));
    final short = _frame((0.48, 0.60, 0.95), (0.52, 0.65, 0.95), (
      0.49,
      0.70,
      0.95,
    ));
    final sHi = angleUncertaintyDeg(hi, 23, 25, 27, _thresholds)!;
    final sLo = angleUncertaintyDeg(lo, 23, 25, 27, _thresholds)!;
    final sShort = angleUncertaintyDeg(short, 23, 25, 27, _thresholds)!;
    expect(sHi, greaterThan(0));
    expect(sLo, greaterThan(sHi));
    expect(sShort, greaterThan(sHi));
  });

  test('hidden landmark returns null', () {
    final f = _frame((0.40, 0.45, 0.95), (0.55, 0.65, 0.20), (
      0.45,
      0.85,
      0.95,
    ));
    expect(angleUncertaintyDeg(f, 23, 25, 27, _thresholds), isNull);
  });
}
