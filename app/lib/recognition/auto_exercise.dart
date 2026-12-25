/// B3 "Détection auto": find the exercise, then hand the recent images to the coach so the
/// repetitions done while it was being recognised are still counted.
library;

import '../core/features.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import 'exercise_classifier.dart';

class AutoExercise {
  AutoExercise(Thresholds t, ExerciseModel model)
    : _extractor = FeatureExtractor(t.visibilityMin),
      _recognizer = Recognizer(t, model),
      _bufferUs = t.value('recognition', 'auto_buffer_s') * 1e6;

  final FeatureExtractor _extractor;
  final Recognizer _recognizer;
  final double _bufferUs;

  /// Images of the last `auto_buffer_s` (null: no pose), oldest first.
  final buffered = <(PoseFrame?, int)>[];

  /// The recognised exercise; null while unknown or at rest.
  String? exercise;

  /// Current probabilities, for the screen.
  Map<String, double>? get probabilities => _recognizer.probabilities;

  String? update(PoseFrame? frame, int t) {
    if (exercise != null) return exercise;
    buffered.add((frame, t));
    while (buffered.isNotEmpty && t - buffered.first.$2 > _bufferUs) {
      buffered.removeAt(0);
    }
    if (frame == null) return null;
    final label = _recognizer.update(_extractor.process(frame));
    if (label != null && label != 'rest') exercise = label;
    return exercise;
  }
}
