// R2 gesture, D3 angle uncertainty and D6 anomaly: Dart gives the same outputs as Python
// (`lab/eval/make_parity_fixtures.py`, tolerance 1e-6).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/anomaly.dart';
import 'package:posecoach/coaching/fatigue.dart';
import 'package:posecoach/coaching/rep_counter.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/gesture.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/core/uncertainty.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/cv_modules.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final width = fixture['width'] as int, height = fixture['height'] as int;
  double d(Object? x) => (x as num).toDouble();

  test('fatigue ascent speed parity (D4)', () {
    final band = thresholds.value('tempo', 'bottom_band_deg');
    for (final (k, c as Map) in (fixture['fatigue'] as List).indexed) {
      final times = (c['t'] as List).cast<int>();
      final angles = (c['angle'] as List).map(d).toList();
      final feats = [
        for (var i = 0; i < times.length; i++)
          Features(
            times[i],
            {'knee_l': angles[i], 'knee_r': angles[i]},
            const {},
            const {},
          ),
      ];
      final speed = ascentSpeed(
        RepEvent(1, 0, times.last, true, const [], feats),
        'squat',
        band,
      );
      final want = c['speed'];
      if (want == null) {
        expect(speed, isNull, reason: 'rep $k');
      } else {
        expect(speed, closeTo(d(want), 1e-6), reason: 'rep $k');
      }
    }
  });

  test('gesture parity', () {
    final detector = HandsUpDetector(thresholds);
    final g = fixture['gesture'] as Map;
    final steps = g['steps'] as List;
    for (final (k, row as List) in (g['frames'] as List).indexed) {
      final t = row[0] as int;
      final pts = row[1] as List?;
      final frame = pts == null
          ? null
          : PoseFrame(
              t,
              [for (final p in pts) Landmark(d(p[0]), d(p[1]), 0, d(p[2]))],
              width,
              height,
            );
      final u = detector.update(frame, t);
      final want = steps[k] as List;
      expect(u.active, want[0], reason: 'image $k');
      expect(u.progress, closeTo(d(want[1]), 1e-6), reason: 'image $k');
      expect(u.triggered, want[2], reason: 'image $k');
    }
  });

  test('uncertainty parity', () {
    for (final (k, c as Map) in (fixture['uncertainty'] as List).indexed) {
      final landmarks = List.filled(landmarkCount, const Landmark(0, 0, 0, 0));
      for (final (j, p as List) in (c['points'] as List).indexed) {
        landmarks[[23, 25, 27][j]] = Landmark(d(p[0]), d(p[1]), 0, d(p[2]));
      }
      final sigma = angleUncertaintyDeg(
        PoseFrame(0, landmarks, width, height),
        23,
        25,
        27,
        thresholds,
      );
      final want = c['sigma'];
      if (want == null) {
        expect(sigma, isNull, reason: 'case $k');
      } else {
        expect(sigma, closeTo(d(want), 1e-6), reason: 'case $k');
      }
    }
  });

  test('anomaly parity', () {
    final detector = AnomalyDetector(thresholds);
    final a = fixture['anomaly'] as Map;
    final results = a['results'] as List;
    for (final (k, row as List) in (a['reps'] as List).indexed) {
      final r = detector.update(
        row[0] == null ? double.nan : d(row[0]),
        d(row[1]),
        d(row[2]),
        learn: row[3] as bool,
      );
      final want = results[k] as List?;
      if (want == null) {
        expect(r, isNull, reason: 'rep $k');
      } else {
        expect(r!.distance, closeTo(d(want[0]), 1e-6), reason: 'rep $k');
        expect(r.atypical, want[1], reason: 'rep $k');
        expect(r.driver, want[2], reason: 'rep $k');
      }
    }
  });
}
