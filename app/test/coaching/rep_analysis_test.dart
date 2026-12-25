// E4: speed, path, alignment and shift match Python.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/rep_analysis.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/savgol.dart';
import 'package:posecoach/core/thresholds.dart';

import '../session/session_controller_test.dart' show frameOf;

void near(List<double?> actual, List expected, String what) {
  expect(actual.length, expected.length, reason: what);
  for (var i = 0; i < actual.length; i++) {
    final e = expected[i] as num?;
    if (e == null) {
      expect(actual[i], isNull, reason: '$what $i');
    } else {
      expect(actual[i], closeTo(e, 1e-6), reason: '$what $i');
    }
  }
}

void nearPoints(List<PathPoint?> actual, List expected, String what) {
  near(
    [for (final p in actual) p?.$1],
    [for (final p in expected) p?[0]],
    '$what x',
  );
  near(
    [for (final p in actual) p?.$2],
    [for (final p in expected) p?[1]],
    '$what y',
  );
}

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final cases = fixture['analysis'] as Map;
  final rows = (fixture['scenarios'] as Map)['squat']['frames'] as List;

  test('the slope of a parabola is exact, a gap stays a gap', () {
    final times = [for (var i = 0; i < 30; i++) i * 0.04 + (i % 3) * 0.004];
    final values = <double?>[for (final t in times) 3 + 2 * t - 5 * t * t];
    values[12] = null;
    final r = savgol(times, values, 9);
    for (var i = 0; i < 30; i++) {
      if (i == 12) {
        expect((r.smooth[i], r.slope[i]), (null, null));
      } else {
        expect(r.slope[i], closeTo(2 - 10 * times[i], 1e-8));
      }
    }
    expect(savgol([0, 1], [1, 2], 9).slope, [null, null]);
  });

  for (final exercise in ['squat', 'dips']) {
    test('$exercise: profile, alignment and shift match Python', () {
      final c = (cases['exercises'] as Map)[exercise] as Map;
      final profiles = [
        for (final cut in cases['cuts'] as List)
          analyse(
            <PoseFrame>[
              for (final row in rows.sublist(cut[0] as int, cut[1] as int))
                if ((row[1] as List).isNotEmpty)
                  frameOf(row[1] as List, row[0] as int, fixture)!,
            ],
            exercise,
            thresholds,
          ),
      ];
      for (final (i, p) in profiles.indexed) {
        final e = (c['profiles'] as List)[i] as Map;
        near(p.angles, e['angles'] as List, 'angle');
        near(p.speeds, e['speeds'] as List, 'speed');
        nearPoints(p.path, e['path'] as List, 'path');
        expect([p.bottom, p.fastestDown, p.fastestUp], e['marks']);
      }
      final pairs = align(profiles[0], profiles[1]);
      expect(pairs, c['pairs']);
      final r = compare(profiles[0], profiles[1], pairs);
      nearPoints(r.shifts, c['shifts'] as List, 'shift');
      expect(r.widest, c['widest']);
    });
  }
}
