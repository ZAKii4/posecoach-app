import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/rep_counter.dart' show RepState;
import 'package:posecoach/core/ghost.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final squat = (fixture['scenarios'] as Map)['squat'] as Map;
  final frames = squat['frames'] as List;
  final ghost = fixture['ghost'] as Map;

  PoseFrame frameAt(int t) {
    final row = frames.firstWhere((r) => r[0] == t) as List;
    return PoseFrame(
      t,
      [
        for (final p in row[1] as List)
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
  }

  test('normalize and place match Python', () {
    for (final want in ghost['normalized'] as List) {
      final got = normalize(
        frameAt(want['t'] as int),
        thresholds.visibilityMin,
      )!;
      expect(got.scale, closeTo(want['scale'] as num, 1e-6));
      expect(got.origin.$1, closeTo(want['origin'][0] as num, 1e-6));
      final placed = place(got.points, (123.0, 234.0), 77.0);
      for (var i = 0; i < got.points.length; i++) {
        final w = (want['points'] as List)[i];
        if (w == null) {
          expect(got.points[i], isNull, reason: 'point $i');
        } else {
          expect(got.points[i]!.$1, closeTo(w[0] as num, 1e-6));
          expect(got.points[i]!.$2, closeTo(w[1] as num, 1e-6));
          final wp = (want['placed'] as List)[i];
          expect(placed[i]!.$1, closeTo(wp[0] as num, 1e-4));
          expect(placed[i]!.$2, closeTo(wp[1] as num, 1e-4));
        }
      }
    }
  });

  test('worked example: knee (0.2, 1.0) on a person with a 100 px torso', () {
    final placed = place([(0.2, 1.0)], (300.0, 400.0), 100.0);
    expect(placed[0]!.$1, closeTo(320, 1e-9));
    expect(placed[0]!.$2, closeTo(500, 1e-9));
  });

  test('pick matches Python for every state and angle', () {
    const angles = [170, 150, 120, 100, 120, 150, 170];
    final samples = [
      for (var i = 0; i < angles.length; i++)
        GhostSample(angles[i].toDouble(), [(i.toDouble(), 0.0)]),
    ];
    for (final c in ghost['picks'] as List) {
      final state = RepState.values.byName(c['state'] as String);
      final got = pick(samples, (c['angle'] as num).toDouble(), state)!;
      expect(
        got[0]!.$1.toInt(),
        c['marker'],
        reason: '${c['state']} ${c['angle']}',
      );
    }
    expect(pick(const [], 120, RepState.descending), isNull);
  });
}
