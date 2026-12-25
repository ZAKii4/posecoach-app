// B3: auto mode recognises the exercise and keeps the images needed to count from the start.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/recognition/auto_exercise.dart';
import 'package:posecoach/recognition/exercise_classifier.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/recognition.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final model = ExerciseModel.parse(jsonEncode(fixture['model']));

  List<PoseFrame> frames(int k) {
    final c = (fixture['cases'] as List)[k] as Map;
    return [
      for (final row in c['frames'] as List)
        PoseFrame(
          row[0] as int,
          [
            for (final p in row[1] as List)
              Landmark(
                (p[0] as num).toDouble(),
                (p[1] as num).toDouble(),
                0,
                (p[2] as num).toDouble(),
              ),
          ],
          c['width'] as int,
          c['height'] as int,
        ),
    ];
  }

  test('squats are recognised; rest is never taken for an exercise', () {
    final auto = AutoExercise(thresholds, model);
    String? found;
    var at = 0;
    for (final (i, f) in frames(0).indexed) {
      found = auto.update(f, f.t);
      if (found != null) {
        at = i;
        break;
      }
    }
    expect(found, 'squat');
    // The buffer reaches back auto_buffer_s (or to the start).
    final span = auto.buffered.last.$2 - auto.buffered.first.$2;
    expect(
      span,
      lessThanOrEqualTo(thresholds.value('recognition', 'auto_buffer_s') * 1e6),
    );
    expect(auto.buffered.length, lessThanOrEqualTo(at + 1));
  });

  test('dips and jump squats are recognised', () {
    for (final (k, want) in [(1, 'dips'), (2, 'jump_squat')]) {
      final auto = AutoExercise(thresholds, model);
      String? found;
      for (final f in frames(k)) {
        found = auto.update(f, f.t);
        if (found != null) break;
      }
      expect(found, want);
    }
  });
}
