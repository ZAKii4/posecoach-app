/// A6: which exercise is being done? Window descriptors, calibrated softmax, held decision.
/// Mirror of `lab/posecoach/recognition.py` (full description there).
/// The model (assets/exercise_classifier.json) is a SYNTHETIC PROTOTYPE until `make train`
/// runs on the filmed people.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import '../core/features.dart';
import '../core/thresholds.dart';

const descriptors = [
  'knee_min',
  'knee_range',
  'elbow_min',
  'elbow_range',
  'hip_angle_range',
  'trunk_mean',
  'hip_y_range',
  'shoulder_y_range',
  'ankle_y_range',
  'wrist_shoulder_mean',
];

double? _pair(Features f, String name) {
  final values = [?f.angles['${name}_l'], ?f.angles['${name}_r']];
  return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
}

/// The 10 descriptors of a window; null when fewer than half the frames have the signal.
List<double?> windowDescriptors(List<Features> window) {
  List<double>? known(double? Function(Features) of) {
    final values = [for (final f in window) ?of(f)];
    return values.isNotEmpty && 2 * values.length >= window.length
        ? values
        : null;
  }

  double? minOf(List<double>? v) => v?.reduce(math.min);
  double? rangeOf(List<double>? v) =>
      v == null ? null : v.reduce(math.max) - v.reduce(math.min);
  double? meanOf(List<double>? v) =>
      v == null ? null : v.reduce((a, b) => a + b) / v.length;

  final knee = known((f) => _pair(f, 'knee'));
  final elbow = known((f) => _pair(f, 'elbow'));
  return [
    minOf(knee),
    rangeOf(knee),
    minOf(elbow),
    rangeOf(elbow),
    rangeOf(known((f) => _pair(f, 'hip'))),
    meanOf(known((f) => f.angles['trunk'])),
    rangeOf(known((f) => f.measures['hip_y'])),
    rangeOf(known((f) => f.measures['shoulder_y'])),
    rangeOf(known((f) => f.measures['ankle_y'])),
    meanOf(known((f) => f.measures['wrist_shoulder'])),
  ];
}

class ExerciseModel {
  ExerciseModel._(
    this.labels,
    this.mean,
    this.scale,
    this.coef,
    this.intercept,
    this.temperature,
    this.status,
  );

  factory ExerciseModel.parse(String text) {
    final m = jsonDecode(text) as Map<String, dynamic>;
    List<double> numbers(Object? list) => [
      for (final v in list as List) (v as num).toDouble(),
    ];
    final model = ExerciseModel._(
      [for (final l in m['labels'] as List) l as String],
      numbers(m['mean']),
      numbers(m['scale']),
      [for (final row in m['coef'] as List) numbers(row)],
      numbers(m['intercept']),
      (m['temperature'] as num).toDouble(),
      m['status'] as String,
    );
    final names = [for (final d in m['descriptors'] as List) d as String];
    if (names.join(',') != descriptors.join(',') ||
        model.coef.length != model.labels.length ||
        model.coef.any((row) => row.length != descriptors.length)) {
      throw const FormatException('exercise model does not match the app');
    }
    return model;
  }

  final List<String> labels;
  final List<double> mean, scale, intercept;
  final List<List<double>> coef;
  final double temperature;
  final String status;

  /// Calibrated softmax of the linear scores; a missing descriptor counts as the mean.
  Map<String, double> probabilities(List<double?> values) {
    final z = [
      for (var i = 0; i < values.length; i++)
        values[i] == null ? 0.0 : (values[i]! - mean[i]) / scale[i],
    ];
    final scores = [
      for (var k = 0; k < labels.length; k++)
        (intercept[k] +
                [for (var i = 0; i < z.length; i++) coef[k][i] * z[i]]
                    .fold(0.0, (a, b) => a + b)) /
            temperature,
    ];
    final top = scores.reduce(math.max);
    final exps = [for (final s in scores) math.exp(s - top)];
    final total = exps.reduce((a, b) => a + b);
    return {for (var k = 0; k < labels.length; k++) labels[k]: exps[k] / total};
  }
}

/// Streaming exercise recognition with a held decision (null until a label is held).
class Recognizer {
  Recognizer(Thresholds t, this.model)
    : windowUs = (t.value('recognition', 'window_s') * 1e6).round(),
      hopUs = (t.value('recognition', 'hop_s') * 1e6).round(),
      holdUs = t.value('recognition', 'hold_s') * 1e6,
      confidenceMin = t.value('recognition', 'confidence_min');

  final ExerciseModel model;
  final int windowUs, hopUs;
  final double holdUs, confidenceMin;
  final _window = Queue<Features>();
  int? _nextT;
  String? _candidate;
  int _since = 0;
  String? label;
  Map<String, double>? probabilities;

  void reset() {
    _window.clear();
    _nextT = null;
    _candidate = null;
    _since = 0;
    label = null;
    probabilities = null;
  }

  String? update(Features features) {
    final t = features.t;
    _window.add(features);
    while (t - _window.first.t > windowUs) {
      _window.removeFirst();
    }
    _nextT ??= _window.first.t + windowUs;
    if (t < _nextT!) return label;
    _nextT = t + hopUs;
    final p = model.probabilities(windowDescriptors(_window.toList()));
    probabilities = p;
    var best = p.keys.first;
    for (final k in p.keys) {
      if (p[k]! > p[best]!) best = k;
    }
    if (p[best]! < confidenceMin) {
      _candidate = null;
      return label;
    }
    if (best != _candidate) {
      _candidate = best;
      _since = t;
    }
    if (t - _since >= holdUs) label = best;
    return label;
  }
}
