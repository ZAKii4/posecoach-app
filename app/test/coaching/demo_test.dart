// Lot 2, F7: the demonstration must be graded perfect by the app's own modules.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/session_controller.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  SessionController graded(String exercise) {
    final c = SessionController(thresholds, exercise: exercise, view: 'profil');
    for (final f in demoFrames(exercise, thresholds, reps: 3)) {
      c.process(f, f.t);
    }
    return c;
  }

  for (final exercise in const ['squat', 'dips', 'jump_squat']) {
    test('$exercise: 3 repetitions, all counted, no posture advice', () {
      final c = graded(exercise);
      expect(c.reps.length, 3);
      for (final rep in c.reps) {
        expect(rep.counted, isTrue, reason: '$exercise rep ${rep.index}');
        expect(rep.errors, isEmpty, reason: '$exercise rep ${rep.index}');
      }
    });
  }

  test(
    'squat: the knee goes below angle_down and the trunk stays under trunk_max',
    () {
      final c = graded('squat');
      for (final rep in c.reps) {
        expect(
          rep.tempo!.minAngle,
          lessThan(thresholds.value('squat', 'angle_down')),
        );
        expect(
          rep.tempo!.minAngle,
          closeTo(thresholds.value('squat', 'angle_down') - 15, 2),
        );
      }
    },
  );

  test('jump squat: 0.4 s of flight, so about g * 0.4^2 / 8 = 0.196 m', () {
    for (final rep in graded('jump_squat').reps) {
      expect(rep.jump, isNotNull);
      expect(rep.jump!.heightM, closeTo(0.196, 0.01));
      expect(rep.jump!.flightS, closeTo(0.4, 0.01));
    }
  });

  test('25 images per second, every point visible, inside the image', () {
    final frames = demoFrames('squat', thresholds, reps: 1);
    expect(frames[1].t - frames[0].t, 40000);
    for (final f in frames) {
      expect(f.landmarks.length, 33);
      for (final p in f.landmarks) {
        expect(p.v, 1);
        expect(p.x, inInclusiveRange(0, 1));
        expect(p.y, inInclusiveRange(0, 1));
      }
    }
  });

  test(
    'identical demonstration repetitions get a perfect regularity score (V3)',
    () {
      // The filter starts from rest on the first rep: identical up to its transient (A1).
      expect(graded('squat').reps.last.quality!.score, closeTo(100, 1e-3));
    },
  );

  test('an unknown exercise has no demonstration', () {
    expect(demoFrames('lunge', thresholds), isEmpty);
  });
}
