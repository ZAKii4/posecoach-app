// A6: the Dart recognizer says the same as Python at every image (labels and probabilities).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/recognition/exercise_classifier.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/recognition.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final model = ExerciseModel.parse(jsonEncode(fixture['model']));

  test('the shipped model is the trained one and is readable', () {
    final shipped = ExerciseModel.parse(
      File('assets/exercise_classifier.json').readAsStringSync(),
    );
    expect(shipped.labels, ['squat', 'dips', 'jump_squat', 'rest']);
    // Same model as the lab's (make export), whatever it was trained on.
    final trained = jsonDecode(
      File('../models/exercise_classifier.json').readAsStringSync(),
    ) as Map;
    expect(shipped.status, trained['status']);
  });

  test('a model that does not match the app is refused', () {
    final broken = Map<String, dynamic>.from(fixture['model'] as Map)
      ..['descriptors'] = ['knee_min'];
    expect(
      () => ExerciseModel.parse(jsonEncode(broken)),
      throwsFormatException,
    );
  });

  for (final (i, c as Map) in (fixture['cases'] as List).indexed) {
    test('recognition parity, case $i', () {
      final extractor = FeatureExtractor(thresholds.visibilityMin);
      final recognizer = Recognizer(thresholds, model);
      final feats = <Features>[];
      final steps = c['steps'] as List;
      for (final (k, row as List) in (c['frames'] as List).indexed) {
        final frame = PoseFrame(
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
        );
        final f = extractor.process(frame);
        feats.add(f);
        final held = recognizer.update(f);
        final want = steps[k] as Map;
        expect(held, want['label'], reason: 'label at $k');
        final probs = want['probs'] as List?;
        if (probs == null) {
          expect(recognizer.probabilities, isNull);
        } else {
          for (final (j, label) in model.labels.indexed) {
            expect(
              recognizer.probabilities![label],
              closeTo(probs[j] as num, 1e-9),
              reason: '$label at $k',
            );
          }
        }
      }
      final last = windowDescriptors(feats.sublist(feats.length - 60));
      for (final (j, want) in (c['last_window'] as List).indexed) {
        if (want == null) {
          expect(last[j], isNull);
        } else {
          expect(last[j], closeTo(want as num, 1e-6), reason: descriptors[j]);
        }
      }
    });
  }
}
