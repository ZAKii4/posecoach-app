// A5: centre of mass, balance, tilts and composite score, against the Python outputs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/biomech.dart';
import 'package:posecoach/coaching/score.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  void near(double? got, Object? want, String reason) {
    if (want == null) {
      expect(got, isNull, reason: reason);
    } else {
      expect(got, closeTo(want as num, 1e-6), reason: reason);
    }
  }

  test('centre of mass, base ratio and tilts match Python', () {
    final cases = fixture['biomech'] as List;
    expect(cases, hasLength(40));
    for (final (i, c as Map) in cases.indexed) {
      final frame = PoseFrame(
        0,
        [
          for (final p in c['points'] as List)
            Landmark(
              (p[0] as num).toDouble(),
              (p[1] as num).toDouble(),
              0,
              (p[2] as num).toDouble(),
            ),
        ],
        fixture['width'] as int,
        fixture['height'] as int,
      );
      final com = centreOfMass(frame, thresholds);
      final want = c['com'] as List?;
      if (want == null) {
        expect(com, isNull, reason: 'com $i');
      } else {
        near(com!.x, want[0], 'com x $i');
        near(com.y, want[1], 'com y $i');
        near(
          baseRatio(frame, com, thresholds.visibilityMin),
          c['base_ratio'],
          'base $i',
        );
      }
      near(
        tiltDeg(frame, 23, 24, thresholds.visibilityMin),
        c['pelvis'],
        'pelvis $i',
      );
      near(
        tiltDeg(frame, 11, 12, thresholds.visibilityMin),
        c['shoulders'],
        'shoulders $i',
      );
    }
  });

  test('the composite score and its parts match Python', () {
    for (final (i, c as Map) in (fixture['score'] as List).indexed) {
      final a = c['args'] as Map;
      final s = repScore(
        thresholds,
        exercise: a['exercise'] as String,
        minAngle: (a['min_angle'] as num?)?.toDouble(),
        errors: a['errors'] as int?,
        descentS: (a['descent_s'] as num?)?.toDouble(),
        regularity: (a['regularity'] as num?)?.toDouble(),
        kneeDiff: (a['knee_diff'] as num?)?.toDouble(),
        view: a['view'] as String,
      );
      final parts = s.parts.values.toList();
      for (var k = 0; k < 5; k++) {
        near(parts[k], (c['parts'] as List)[k], 'part $i.$k');
      }
      near(s.total, c['total'], 'total $i');
    }
  });
}
