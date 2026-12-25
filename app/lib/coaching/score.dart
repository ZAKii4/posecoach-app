/// A5: transparent composite score of one repetition, 0 to 100.
/// Mirror of `lab/posecoach/score.py` (full description there).
library;

import '../core/thresholds.dart';

class RepScore {
  const RepScore(
    this.amplitude,
    this.posture,
    this.control,
    this.regularity,
    this.symmetry,
    this.total,
  );

  final double? amplitude, posture, control, regularity, symmetry, total;

  Map<String, double?> get parts => {
    'amplitude': amplitude,
    'posture': posture,
    'control': control,
    'regularity': regularity,
    'symmetry': symmetry,
  };
}

/// French labels of the sub-scores, in display order.
const scoreLabels = {
  'amplitude': 'Amplitude',
  'posture': 'Posture',
  'control': 'Contrôle',
  'regularity': 'Régularité',
  'symmetry': 'Symétrie',
};

double _clamp(double x) => 100 * (x < 0 ? 0 : (x > 1 ? 1 : x));

RepScore repScore(
  Thresholds t, {
  required String exercise,
  required double? minAngle,
  required int? errors,
  required double? descentS,
  required double? regularity,
  required double? kneeDiff,
  required String view,
}) {
  final up = t.value(exercise, 'angle_up'),
      down = t.value(exercise, 'angle_down');
  final amplitude = minAngle == null
      ? null
      : _clamp((up - minAngle) / (up - down));
  final posture = errors == null
      ? null
      : _clamp(1 - t.value('score', 'error_penalty') * errors);
  final control = descentS == null
      ? null
      : _clamp(descentS / t.value('score', 'descent_target_s'));
  final symmetry = view == 'face' && kneeDiff != null
      ? _clamp(1 - kneeDiff / t.value('score', 'symmetry_scale_deg'))
      : null;
  final partial = RepScore(
    amplitude,
    posture,
    control,
    regularity,
    symmetry,
    null,
  );
  final weights =
      (t.data['score'] as Map<String, dynamic>)['weights']
          as Map<String, dynamic>;
  var sum = 0.0, weight = 0.0;
  partial.parts.forEach((k, v) {
    if (v == null) return;
    final w = (weights[k] as num).toDouble();
    sum += w * v;
    weight += w;
  });
  return RepScore(
    amplitude,
    posture,
    control,
    regularity,
    symmetry,
    weight > 0 ? sum / weight : null,
  );
}

/// Mean of each sub-score and of the total over [scores] (a part missing everywhere stays null).
RepScore? meanRepScore(List<RepScore> scores) {
  if (scores.isEmpty) return null;
  double? mean(double? Function(RepScore) of) {
    final values = [for (final s in scores) ?of(s)];
    return values.isEmpty
        ? null
        : values.reduce((a, b) => a + b) / values.length;
  }

  return RepScore(
    mean((s) => s.amplitude),
    mean((s) => s.posture),
    mean((s) => s.control),
    mean((s) => s.regularity),
    mean((s) => s.symmetry),
    mean((s) => s.total),
  );
}
