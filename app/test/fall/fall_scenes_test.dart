// E6: the simulated scenes go through the real detector and teach what they claim.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/fall/fall_detector.dart';
import 'package:posecoach/fall/fall_scenes.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final limit = thresholds.value('fall', 'hip_vy_min');
  List<FallStep> play(int i) => playScene(FallScene.all[i], thresholds);
  double peak(List<FallStep> s) =>
      s.map((e) => e.reading!.speed).reduce(math.max);
  List<FallState> states(List<FallStep> s) => [
    for (var i = 0; i < s.length; i++)
      if (i == 0 || s[i].state != s[i - 1].state) s[i].state,
  ];

  test('sitting: never fast enough, never lying', () {
    final s = play(0);
    expect(states(s), [FallState.normal]);
    expect(peak(s), inExclusiveRange(0.3, limit));
    expect(s.any((e) => e.reading!.lying), isFalse);
  });

  test('lying down gently: lying at the end, still no alert', () {
    final s = play(1);
    expect(states(s), [FallState.normal]);
    expect(s.last.reading!.lying, isTrue);
    expect(peak(s), lessThan(limit));
  });

  test('a fall: impact, confirmation, alert after confirm_s of stillness', () {
    final s = play(2);
    expect(states(s), [
      FallState.normal,
      FallState.impact,
      FallState.confirming,
      FallState.alert,
    ]);
    expect(peak(s), greaterThan(limit));
    final still = s.where((e) => e.state == FallState.confirming).last;
    expect(
      still.reading!.stillS,
      closeTo(thresholds.value('fall', 'confirm_s'), 0.05),
    );
  });

  test('a fall then standing up: cancelled, back to normal, no alert', () {
    expect(states(play(3)), [
      FallState.normal,
      FallState.impact,
      FallState.confirming,
      FallState.cancelled,
      FallState.normal,
    ]);
  });

  test('every scene stays inside the image; reading resets without a pose', () {
    for (final scene in FallScene.all) {
      for (final f in scene.frames()) {
        for (final p in f.landmarks) {
          expect(p.x, inInclusiveRange(0, 1), reason: '${scene.title} ${f.t}');
          expect(p.y, inInclusiveRange(0, 1), reason: '${scene.title} ${f.t}');
        }
      }
    }
    final d = FallDetector(thresholds);
    d.process(FallScene.all.first.frames().first);
    expect(d.reading, isNotNull);
    d.tick(40000);
    expect(d.reading, isNull);
  });
}
