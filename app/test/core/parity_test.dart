// The Dart modules must reproduce the Python outputs (tolerance: 0.5 degrees).
// Fixtures: `lab/eval/make_parity_fixtures.py`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/form_checker.dart';
import 'package:posecoach/coaching/rep_counter.dart';
import 'package:posecoach/coaching/jump_height.dart';
import 'package:posecoach/coaching/mobility.dart';
import 'package:posecoach/coaching/tempo.dart';
import 'package:posecoach/coaching/trajectory.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/stabilizer.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/core/view.dart';
import 'package:posecoach/fall/fall_detector.dart';

void expectClose(Map<String, double?> actual, Map expected, String where) {
  expect(actual.keys.toSet(), expected.keys.toSet(), reason: where);
  for (final entry in expected.entries) {
    final value = entry.value as num?;
    final got = actual[entry.key];
    if (value == null) {
      expect(got, isNull, reason: '$where ${entry.key}');
    } else {
      // 0.5 degrees for angles; relative for speeds, which are much larger.
      final tolerance = 0.5 + value.abs() * 1e-6;
      expect(got, closeTo(value, tolerance), reason: '$where ${entry.key}');
    }
  }
}

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  (fixture['scenarios'] as Map).forEach((name, scenario) {
    test('same outputs as Python: $name', () {
      final extractor = FeatureExtractor(thresholds.visibilityMin);
      final counter = RepCounter(thresholds);
      final detector = FallDetector(thresholds);
      final stabilizers = {
        for (final method in stabilizerMethods)
          method: Stabilizer(
            thresholds.withValue('stabilizer', 'method', method),
          ),
      };
      final viewer = ViewDetector(thresholds);
      final exercise = (name as String).startsWith('fall') ? 'squat' : name;
      final expected = scenario['expected'] as Map;
      final frames = scenario['frames'] as List;
      final events = <RepEvent>[];

      for (var i = 0; i < frames.length; i++) {
        final t = frames[i][0] as int;
        final points = frames[i][1] as List;
        final state = expected['fall'][i] as String;
        if (points.isEmpty) {
          expect(detector.tick(t).name, state, reason: 'image $i');
          continue;
        }
        final frame = PoseFrame(
          t,
          [
            for (final p in points)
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
        final wantView = expected['view'][i] as List;
        final ratio = viewRatio(frame, thresholds.visibilityMin);
        if (wantView[0] == null) {
          expect(ratio, isNull, reason: 'view ratio $i');
        } else {
          expect(ratio, closeTo(wantView[0] as num, 1e-6), reason: 'ratio $i');
        }
        expect(viewer.update(frame), wantView[1], reason: 'view label $i');
        final wantByMethod = expected['stabilized'][i] as Map;
        final smoothedBy = <String, PoseFrame>{};
        for (final MapEntry(key: method, value: stabilizer)
            in stabilizers.entries) {
          final smoothed = smoothedBy[method] = stabilizer.update(frame);
          final wantSmooth = wantByMethod[method] as List;
          for (var k = 0; k < const [11, 23, 25, 27].length; k++) {
            final point = smoothed.landmarks[const [11, 23, 25, 27][k]];
            expect(
              point.x,
              closeTo(wantSmooth[k][0] as num, 1e-6),
              reason: '$method smoothed x $i/$k',
            );
            expect(
              point.y,
              closeTo(wantSmooth[k][1] as num, 1e-6),
              reason: '$method smoothed y $i/$k',
            );
          }
        }
        // A1: the app session smooths the coached exercises with the active filter.
        final active = stabilizers[thresholds.text('stabilizer', 'method')]!;
        final features = extractor.process(
          active.appliesTo(exercise) ? smoothedBy[active.method]! : frame,
        );
        final want = expected['features'][i] as Map;
        expectClose(features.angles, want['angles'] as Map, 'image $i');
        expectClose(features.velocities, want['velocities'] as Map, 'image $i');
        expectClose(features.measures, want['measures'] as Map, 'image $i');
        expect(detector.process(frame).name, state, reason: 'image $i');
        final event = counter.update(features, exercise);
        if (event != null) events.add(event);
      }

      final reps = expected['reps'] as List;
      expect(events.length, reps.length);
      for (var i = 0; i < reps.length; i++) {
        final event = events[i], want = reps[i] as Map;
        expect(event.index, want['index']);
        expect(event.startT, want['start_t']);
        expect(event.endT, want['end_t']);
        expect(event.counted, want['counted']);
        expect(event.errors, want['errors']);
        final mobility = deepest(event.features);
        final wantMobility = want['mobility'] as List?;
        if (wantMobility == null) {
          expect(mobility, isNull, reason: 'mobility $i');
        } else {
          final got = [mobility!.knee, mobility.shin, mobility.trunk];
          for (var k = 0; k < 3; k++) {
            if (wantMobility[k] == null) {
              expect(got[k], isNull, reason: 'mobility $i.$k');
            } else {
              expect(
                got[k],
                closeTo(wantMobility[k] as num, 1e-6),
                reason: 'mobility $i.$k',
              );
            }
          }
        }
        final paths = repPaths(event);
        for (final (name, path) in [
          ('shoulder', paths.shoulder),
          ('hip', paths.hip),
        ]) {
          final wantPath = want['paths'][name] as List?;
          if (wantPath == null) {
            expect(path, isNull, reason: 'path $name $i');
            continue;
          }
          expect(
            path!.horizontal,
            closeTo(wantPath[0] as num, 1e-6),
            reason: '$name $i',
          );
          expect(
            path.vertical,
            closeTo(wantPath[1] as num, 1e-6),
            reason: '$name $i',
          );
          if (wantPath[2] == null) {
            expect(path.ratio, isNull);
          } else {
            expect(
              path.ratio,
              closeTo(wantPath[2] as num, 1e-6),
              reason: '$name $i',
            );
          }
          expect(path.points.length, wantPath[3], reason: '$name $i');
        }
        final tempo = repTempo(event, exercise, thresholds);
        if (want['tempo'] == null) {
          expect(tempo, isNull, reason: 'tempo $i');
        } else {
          final got = [
            tempo!.descentS,
            tempo.bottomS,
            tempo.ascentS,
            tempo.minAngle,
            tempo.rangeDeg,
          ];
          for (var k = 0; k < 5; k++) {
            expect(
              got[k],
              closeTo(want['tempo'][k] as num, 1e-6),
              reason: 'tempo $i.$k',
            );
          }
        }
        // Like the app session and Python: a height only for the jump squat.
        final jump = exercise == 'jump_squat'
            ? jumpHeight(event, thresholds)
            : null;
        if (want['jump'] == null) {
          expect(jump, isNull, reason: 'jump $i');
        } else {
          expect(
            jump!.heightM,
            closeTo(want['jump']['height_m'] as num, 1e-6),
            reason: 'jump height $i',
          );
          expect(
            jump.flightS,
            closeTo(want['jump']['flight_s'] as num, 1e-6),
            reason: 'jump flight $i',
          );
        }
        for (final view in const ['face', 'profil']) {
          expect(
            FormChecker(thresholds, view).check(event.features, exercise),
            want['form'][view],
            reason: 'rep $i $view',
          );
        }
      }
    });
  });
}
