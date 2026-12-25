/// R1 (D6): atypical repetition detection via regularized Mahalanobis distance.
/// Mirror of `lab/posecoach/anomaly.py` (parity checked by `test/coaching/anomaly_test.dart`).
library;

import 'dart:math' as math;

import '../core/thresholds.dart';

const _names = ['amplitude', 'descent', 'ascent'];

class AnomalyResult {
  const AnomalyResult(this.distance, this.atypical, this.driver);

  final double distance;
  final bool atypical;
  final String driver;
}

List<List<double>>? _invert3x3(List<List<double>> m) {
  final a = m[0][0], b = m[0][1], c = m[0][2];
  final d = m[1][0], e = m[1][1], f = m[1][2];
  final g = m[2][0], h = m[2][1], i = m[2][2];
  final c00 = e * i - f * h;
  final c01 = -(d * i - f * g);
  final c02 = d * h - e * g;
  final det = a * c00 + b * c01 + c * c02;
  if (!det.isFinite || det.abs() <= 1e-12) return null;
  final c10 = -(b * i - c * h);
  final c11 = a * i - c * g;
  final c12 = -(a * h - b * g);
  final c20 = b * f - c * e;
  final c21 = -(a * f - c * d);
  final c22 = a * e - b * d;
  final inv = 1.0 / det;
  return [
    [c00 * inv, c10 * inv, c20 * inv],
    [c01 * inv, c11 * inv, c21 * inv],
    [c02 * inv, c12 * inv, c22 * inv],
  ];
}

/// Personalized multivariate outlier detector for repetitions in a session.
class AnomalyDetector {
  AnomalyDetector(Thresholds thresholds)
    : minReference = thresholds.value('anomaly', 'min_reference').round(),
      threshold = thresholds.value('anomaly', 'threshold'),
      _floors = [
        math.pow(thresholds.value('anomaly', 'floor_range_deg'), 2).toDouble(),
        math.pow(thresholds.value('anomaly', 'floor_time_s'), 2).toDouble(),
        math.pow(thresholds.value('anomaly', 'floor_time_s'), 2).toDouble(),
      ];

  final int minReference;
  final double threshold;
  final List<double> _floors;
  final List<List<double>> _history = [];

  AnomalyResult? update(
    double rangeDeg,
    double descentS,
    double ascentS, {
    bool learn = true,
  }) {
    final x = [rangeDeg, descentS, ascentS];
    if (x.any((v) => !v.isFinite)) return null;
    AnomalyResult? result;
    if (_history.length >= minReference) {
      final n = _history.length;
      final mu = [
        for (var j = 0; j < 3; j++)
          _history.fold(0.0, (s, row) => s + row[j]) / n,
      ];
      final diff = [for (var j = 0; j < 3; j++) x[j] - mu[j]];
      final cov = List.generate(3, (_) => List<double>.filled(3, 0));
      for (final row in _history) {
        final d = [for (var j = 0; j < 3; j++) row[j] - mu[j]];
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 3; c++) {
            cov[r][c] += d[r] * d[c];
          }
        }
      }
      final denom = math.max(1, n - 1);
      for (var r = 0; r < 3; r++) {
        for (var c = 0; c < 3; c++) {
          cov[r][c] /= denom;
        }
        cov[r][r] += _floors[r];
      }
      final inv = _invert3x3(cov);
      if (inv != null) {
        var quad = 0.0;
        for (var r = 0; r < 3; r++) {
          for (var c = 0; c < 3; c++) {
            quad += diff[r] * inv[r][c] * diff[c];
          }
        }
        final dist = math.sqrt(math.max(0.0, quad));
        var best = 0;
        var bestZ = -1.0;
        for (var j = 0; j < 3; j++) {
          final z = diff[j].abs() / math.sqrt(cov[j][j]);
          if (z > bestZ) {
            bestZ = z;
            best = j;
          }
        }
        result = AnomalyResult(dist, dist >= threshold, _names[best]);
      }
    }
    if (learn && (result == null || !result.atypical)) {
      _history.add(x);
    }
    return result;
  }
}

/// French label for the anomaly driver.
String anomalyDriverLabel(String driver) => switch (driver) {
  'amplitude' => 'amplitude',
  'descent' => 'descente',
  'ascent' => 'montée',
  _ => driver,
};
