// R3: real-time visual tempo pacer tests.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/pacer.dart';
import 'package:posecoach/core/thresholds.dart';

final _thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

void main() {
  test('pacer cycles smoothly through descent, hold, ascent and top', () {
    final p = TempoPacer(_thresholds);
    expect(p.cycleS, closeTo(4.6, 1e-9));

    final start = p.at(0);
    expect(start.targetDepth, closeTo(0, 1e-9));
    expect(start.phaseLabel, 'Descends');

    final midDown = p.at(1.0);
    expect(midDown.targetDepth, closeTo(0.5, 1e-9));
    expect(midDown.phaseLabel, 'Descends');

    final bottom = p.at(2.4);
    expect(bottom.targetDepth, 1.0);
    expect(bottom.phaseLabel, 'Tiens');

    final midUp = p.at(3.4);
    expect(midUp.targetDepth, closeTo(0.5, 1e-9));
    expect(midUp.phaseLabel, 'Remonte');

    final top = p.at(4.3);
    expect(top.targetDepth, 0.0);
    expect(top.phaseLabel, 'Prêt');

    // Wraps cleanly to the next cycle
    expect(p.at(p.cycleS + 1.0).targetDepth, closeTo(0.5, 1e-9));
  });
}
