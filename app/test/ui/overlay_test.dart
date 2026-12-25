// B1: colours, depth gauge, joint arc, centre of mass and placement countdown.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/ui/augmented_painter.dart';
import 'package:posecoach/ui/overlay.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

PoseFrame frameWith(Map<int, (double, double)> points, {double v = 0.95}) =>
    PoseFrame(
      0,
      [
        for (var i = 0; i < 33; i++)
          points.containsKey(i)
              ? Landmark(points[i]!.$1, points[i]!.$2, 0, v)
              : const Landmark(0.5, 0.5, 0, 0),
      ],
      1000,
      1000,
    );

/// A standing body inside the image: every framing landmark well within the margins.
PoseFrame standing({double dx = 0}) => frameWith({
  for (final (i, x, y) in [
    (11, 0.45, 0.3), (12, 0.55, 0.3), (23, 0.46, 0.55), (24, 0.54, 0.55), //
    (25, 0.46, 0.72), (26, 0.54, 0.72), (27, 0.46, 0.9), (28, 0.54, 0.9),
  ])
    i: (x + dx, y),
});

void main() {
  test('depth progress: 0 standing, 1 at the target, clamped', () {
    expect(depthProgress(thresholds, 'squat', 170), 0);
    expect(depthProgress(thresholds, 'squat', 160), 0);
    expect(depthProgress(thresholds, 'squat', 130), closeTo(0.5, 1e-12));
    expect(depthProgress(thresholds, 'squat', 80), 1);
    expect(depthProgress(thresholds, 'squat', null), isNull);
  });

  test('progress colour goes red, amber, green', () {
    expect(progressColor(thresholds, 0), red);
    expect(progressColor(thresholds, 0.5), amber);
    expect(progressColor(thresholds, 1), green);
  });

  test('trunk colour against the exercise limit', () {
    expect(trunkColor(thresholds, 'squat', 10), green);
    expect(trunkColor(thresholds, 'squat', 40), amber);
    expect(trunkColor(thresholds, 'squat', 50), red);
    expect(trunkColor(thresholds, 'jump_squat', 50), isNull);
  });

  test('knee arc: the interior angle, centred on the knee', () {
    // Hip straight above the knee, ankle straight to the right: 90 degrees.
    final f = frameWith({23: (0.5, 0.3), 25: (0.5, 0.5), 27: (0.7, 0.5)});
    final arc = jointArc(f, 'squat', 0.5, 0.35, 1000, 1000)!;
    expect(arc.centre, const Offset(500, 500));
    expect(arc.degrees, closeTo(90, 1e-9));
    expect(arc.radius, closeTo(0.35 * 200, 1e-9));
    expect(arc.sweep.abs(), closeTo(math.pi / 2, 1e-9));
    expect(jointArc(frameWith({}), 'squat', 0.5, 0.35, 1000, 1000), isNull);
  });

  test(
    'placement: hold, countdown 3-2-1, go; leaving the frame starts again',
    () {
      final guide = PlacementGuide(thresholds);
      expect(guide.update(null, 0), PlacementPhase.searching);
      expect(guide.update(standing(), 0), PlacementPhase.placed);
      expect(guide.update(standing(), 999999), PlacementPhase.placed);
      expect(guide.update(standing(), 1000000), PlacementPhase.countdown);
      expect(guide.remaining, 3);
      expect(guide.update(standing(), 2500000), PlacementPhase.countdown);
      expect(guide.remaining, 2);
      // Walking out of the frame resets the hold.
      expect(
        guide.update(standing(dx: 0.6), 2600000),
        PlacementPhase.searching,
      );
      expect(guide.update(standing(), 3000000), PlacementPhase.placed);
      expect(guide.update(standing(), 7000000), PlacementPhase.go);
      // After "go", the frame no longer matters.
      expect(guide.update(null, 8000000), PlacementPhase.go);
    },
  );

  test('depth rail: right edge, quarter ticks, target at the bottom', () {
    final r = depthRail(const Size(400, 800));
    expect(r.rail.right, closeTo(400 - 18, 1e-9));
    expect(r.rail.top, 200);
    expect(r.rail.height, 400);
    expect(r.ticks, [300, 400, 500]);
    expect(r.targetY, 600);
  });

  test('a countdown setting replaces the config countdown', () {
    final guide = PlacementGuide(thresholds, countdownS: 10);
    guide.update(standing(), 0);
    expect(guide.update(standing(), 1000000), PlacementPhase.countdown);
    expect(guide.remaining, 10);
    // Past the config countdown (3 s), still counting down.
    expect(guide.update(standing(), 5500000), PlacementPhase.countdown);
    expect(guide.remaining, 6);
    expect(guide.update(standing(), 11000000), PlacementPhase.go);
  });
}
