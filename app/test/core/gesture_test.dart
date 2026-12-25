// R2: touchless hands-up gesture control tests (mirror of tests/test_gesture.py).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/gesture.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';

final _thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

PoseFrame _pose(
  int tUs, {
  double wristLY = 0.6,
  double wristRY = 0.6,
  double wristV = 0.9,
}) {
  final pts = List<Landmark>.filled(33, const Landmark(0.5, 0.5, 0, 0));
  pts[0] = const Landmark(0.5, 0.20, 0, 0.95);
  pts[11] = const Landmark(0.45, 0.30, 0, 0.95);
  pts[12] = const Landmark(0.55, 0.30, 0, 0.95);
  pts[23] = const Landmark(0.46, 0.55, 0, 0.95);
  pts[24] = const Landmark(0.54, 0.55, 0, 0.95);
  pts[15] = Landmark(0.42, wristLY, 0, wristV);
  pts[16] = Landmark(0.58, wristRY, 0, wristV);
  return PoseFrame(tUs, pts, 480, 640);
}

void main() {
  test('hands-up requires both wrists visible and above the head margin', () {
    expect(
      isHandsUp(_pose(0, wristLY: 0.10, wristRY: 0.10), 0.5, 0.15),
      isTrue,
    );
    expect(
      isHandsUp(_pose(0, wristLY: 0.10, wristRY: 0.25), 0.5, 0.15),
      isFalse,
    );
    expect(
      isHandsUp(_pose(0, wristLY: 0.10, wristRY: 0.10, wristV: 0.2), 0.5, 0.15),
      isFalse,
    );
  });

  test('hold triggers once at 1.5 s then respects cooldown', () {
    final d = HandsUpDetector(_thresholds);
    const step = 100000;
    final triggered = <double>[];
    for (var k = 0; k < 30; k++) {
      final u = d.update(
        _pose(k * step, wristLY: 0.08, wristRY: 0.08),
        k * step,
      );
      if (u.triggered) triggered.add(k * 0.1);
    }
    expect(triggered, hasLength(1));
    expect(triggered.first, closeTo(1.5, 0.05));
  });

  test('brief raise or gap resets progress', () {
    final d = HandsUpDetector(_thresholds);
    final u1 = d.update(_pose(0, wristLY: 0.08, wristRY: 0.08), 0);
    final u2 = d.update(_pose(500000, wristLY: 0.08, wristRY: 0.08), 500000);
    expect(u1.active, isTrue);
    expect(u2.progress, closeTo(0.5 / 1.5, 1e-9));
    final u3 = d.update(_pose(1200000, wristLY: 0.08, wristRY: 0.08), 1200000);
    expect(u3.active, isTrue);
    expect(u3.progress, 0);
    expect(u3.triggered, isFalse);
    final u4 = d.update(_pose(1300000, wristLY: 0.50, wristRY: 0.50), 1300000);
    expect(u4.active, isFalse);
    expect(u4.progress, 0);
  });
}
