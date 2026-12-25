/// V1: profile / front view from the apparent width of shoulders and hips.
///
/// Mirror of `lab/posecoach/view.py`. Concept: docs/vision/V1-detection-vue.md.
library;

import 'dart:collection';
import 'dart:math' as math;

import 'model.dart';
import 'thresholds.dart';

/// r = (shoulder gap + hip gap) / 2 / torso length, in pixels; null if a shoulder or hip
/// is hidden or the torso has no length.
double? viewRatio(PoseFrame frame, double visibilityMin) {
  (double, double)? pixel(int index) {
    final p = frame.landmarks[index];
    // `!(v >= min)` rather than `v < min`: a NaN visibility must not count as visible.
    if (!(p.v >= visibilityMin)) return null;
    final x = p.x * frame.width, y = p.y * frame.height;
    return x.isFinite && y.isFinite ? (x, y) : null;
  }

  final ls = pixel(11), rs = pixel(12), lh = pixel(23), rh = pixel(24);
  if (ls == null || rs == null || lh == null || rh == null) return null;
  double dist((double, double) a, (double, double) b) =>
      math.sqrt(math.pow(a.$1 - b.$1, 2) + math.pow(a.$2 - b.$2, 2));
  (double, double) middle((double, double) a, (double, double) b) =>
      ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2);
  final torso = dist(middle(ls, rs), middle(lh, rh));
  if (torso <= 0) return null;
  return (dist(ls, rs) + dist(lh, rh)) / 2 / torso;
}

/// Median of the last `window` ratios, once `min_samples` are available.
class ViewDetector {
  ViewDetector(Thresholds thresholds)
    : _profilMax = thresholds.value('view', 'profil_max_ratio'),
      _faceMin = thresholds.value('view', 'face_min_ratio'),
      _minSamples = thresholds.value('view', 'min_samples').toInt(),
      _window = thresholds.value('view', 'window').toInt(),
      _visibilityMin = thresholds.visibilityMin;

  final double _profilMax, _faceMin, _visibilityMin;
  final int _minSamples, _window;
  final _ratios = Queue<double>();

  void reset() => _ratios.clear();

  /// True once `min_samples` ratios are in: a null view then means "in between".
  bool get settled => _ratios.length >= _minSamples;

  /// "profil", "face" or null (not enough data, or in between).
  String? update(PoseFrame frame) {
    final ratio = viewRatio(frame, _visibilityMin);
    if (ratio != null) {
      _ratios.addLast(ratio);
      if (_ratios.length > _window) _ratios.removeFirst();
    }
    if (_ratios.length < _minSamples) return null;
    final sorted = _ratios.toList()..sort();
    final n = sorted.length;
    final median = n.isOdd
        ? sorted[n ~/ 2]
        : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
    if (median <= _profilMax) return 'profil';
    if (median >= _faceMin) return 'face';
    return null;
  }
}
