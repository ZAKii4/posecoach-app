// B3 Sérénité: status, confidence over the last second, and a bounded log of changes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/fall/fall_detector.dart';
import 'package:posecoach/session/surveillance_controller.dart';
import 'package:posecoach/session/surveillance_log.dart';

PoseFrame frame(double v) =>
    PoseFrame(0, List.filled(33, Landmark(0.5, 0.5, 0, v)), 100, 100);

final t = Thresholds.parse(File('assets/thresholds.json').readAsStringSync());

void main() {
  const normal = SurveillanceUpdate(FallState.normal, null);
  test('changes of status are logged once each', () {
    final log = SurveillanceLog(t);
    log.update(frame(0.9), 0, normal);
    log.update(frame(0.9), 100000, normal);
    log.update(null, 200000, normal);
    log.update(
      frame(0.9),
      300000,
      const SurveillanceUpdate(FallState.confirming, 4),
    );
    log.update(
      frame(0.9),
      400000,
      const SurveillanceUpdate(FallState.alert, null),
    );
    expect(log.events.map((e) => e.status), [
      WatchStatus.watching,
      WatchStatus.unseen,
      WatchStatus.possibleFall,
      WatchStatus.alert,
    ]);
  });

  test('confidence is the mean visibility of the last second', () {
    final log = SurveillanceLog(t);
    log.update(frame(0.2), 0, normal);
    log.update(frame(1.0), 500000, normal);
    expect(log.confidence, closeTo(0.6, 1e-12));
    log.update(frame(1.0), 1600000, normal); // the 0.2 image is now too old
    expect(log.confidence, closeTo(1.0, 1e-12));
  });

  test('the log keeps the newest events only', () {
    final log = SurveillanceLog(
      t.withValue('surveillance', 'log_max_events', 3),
    );
    for (var i = 0; i < 10; i++) {
      log.add(WatchEvent(i, WatchStatus.test));
    }
    expect(log.events.map((e) => e.t), [7, 8, 9]);
  });
}
