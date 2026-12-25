/// V3: regularity score of a repetition, by DTW against the medoid of the earlier ones.
///
/// Mirror of `lab/posecoach/rep_quality.py`. Concept: docs/vision/V3-note-dtw.md.
library;

import 'dart:math' as math;

import '../core/dtw.dart';
import '../core/thresholds.dart';
import 'rep_counter.dart';

const _qualityJoint = {'squat': 'knee', 'dips': 'elbow'};

class RepQuality {
  const RepQuality(this.score, this.distance);

  /// Score in (0, 100], and the mean DTW cost per aligned pair in degrees.
  final double score, distance;
}

/// Counting angle of each image of the repetition, hidden images skipped.
List<double> repCurve(RepEvent event, String exercise) {
  final joint = _qualityJoint[exercise];
  if (joint == null) return const [];
  return [for (final f in event.features) ?countingAngle(f, joint)];
}

/// `points` values by linear interpolation over the index axis (ends kept).
List<double> resample(List<double> values, int points) {
  if (values.length == 1) return List.filled(points, values[0]);
  return [
    for (var i = 0; i < points; i++)
      () {
        final x = i * (values.length - 1) / (points - 1);
        final low = math.min(x.floor(), values.length - 2);
        return values[low] + (values[low + 1] - values[low]) * (x - low);
      }(),
  ];
}

class RepQualityMonitor {
  RepQualityMonitor(Thresholds t)
    : points = t.value('rep_quality', 'points').toInt(),
      scale = t.value('rep_quality', 'scale_deg'),
      minReference = t.value('rep_quality', 'min_reference').toInt(),
      band =
          (t.value('rep_quality', 'band_ratio') *
                  t.value('rep_quality', 'points'))
              .ceil()
              .clamp(1, 1 << 30);

  final int points, band, minReference;
  final double scale;
  final _curves = <List<double>>[];
  final _pairs = <List<double>>[]; // _pairs[i][j] for j < i

  void reset() {
    _curves.clear();
    _pairs.clear();
  }

  double _distance(int i, int j) => j < i ? _pairs[i][j] : _pairs[j][i];

  /// Null for an uncounted attempt, an unreadable curve, or without enough references.
  RepQuality? update(RepEvent event, String exercise) {
    if (!event.counted) return null;
    return updateCurve(repCurve(event, exercise));
  }

  RepQuality? updateCurve(List<double> values) {
    if (values.length < 2) return null;
    final fresh = resample(values, points);
    final earlier = _curves.length;
    final distances = [
      for (final old in _curves) dtwNormalized(fresh, old, band),
    ];
    RepQuality? result;
    if (earlier >= minReference) {
      var medoid = 0;
      var bestSum = double.infinity;
      for (var i = 0; i < earlier; i++) {
        var sum = 0.0;
        for (var j = 0; j < earlier; j++) {
          if (j != i) sum += _distance(i, j);
        }
        if (sum < bestSum) {
          bestSum = sum;
          medoid = i;
        }
      }
      final distance = distances[medoid];
      result = RepQuality(dtwScore(distance, scale), distance);
    }
    _curves.add(fresh);
    _pairs.add(distances);
    return result;
  }
}
