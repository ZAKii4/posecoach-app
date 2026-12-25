/// V4: the ghost, a reference skeleton drawn over the current one.
///
/// Mirror of `lab/posecoach/ghost.py`. Concept: docs/vision/V4-fantome.md.
library;

import '../coaching/rep_counter.dart' show RepState;
import 'model.dart';
import 'features.dart' show Point, distance, torsoPoints;

typedef Pt = (double, double);

class Normalized {
  const Normalized(this.points, this.origin, this.scale);

  /// 33 points in torso lengths from the hip centre; null if hidden.
  final List<Pt?> points;

  /// Hip centre in pixels, and torso length in pixels.
  final Pt origin;
  final double scale;
}

class GhostSample {
  const GhostSample(this.angle, this.points);

  /// Counting angle of this image in degrees.
  final double angle;
  final List<Pt?> points;
}

/// Null when the torso is not visible or has no length.
Normalized? normalize(PoseFrame frame, double visibilityMin) {
  Point? pixel(int index) {
    final p = frame.landmarks[index];
    // `!(v >= min)` rather than `v < min`: a NaN visibility must not count as visible.
    if (!(p.v >= visibilityMin)) return null;
    final x = p.x * frame.width, y = p.y * frame.height;
    return x.isFinite && y.isFinite ? (x: x, y: y) : null;
  }

  final torso = torsoPoints(pixel);
  if (torso == null) return null;
  final hip = torso.hip;
  final scale = distance(hip, torso.shoulder);
  if (scale <= 0) return null;
  return Normalized(
    [
      for (var i = 0; i < frame.landmarks.length; i++)
        if (pixel(i) case final p?)
          ((p.x - hip.x) / scale, (p.y - hip.y) / scale)
        else
          null,
    ],
    (hip.x, hip.y),
    scale,
  );
}

/// Back to pixels, on a person whose hip centre is [origin] and torso length [scale].
List<Pt?> place(List<Pt?> points, Pt origin, double scale) => [
  for (final p in points)
    if (p == null)
      null
    else
      (origin.$1 + p.$1 * scale, origin.$2 + p.$2 * scale),
];

/// Reference points at the same phase as the current image, or null without samples.
List<Pt?>? pick(List<GhostSample> samples, double angle, RepState state) {
  if (samples.isEmpty) return null;
  var bottom = 0;
  for (var i = 1; i < samples.length; i++) {
    if (samples[i].angle < samples[bottom].angle) bottom = i;
  }
  if (state == RepState.bottom) return samples[bottom].points;
  final Iterable<int> half;
  if (state == RepState.ascending) {
    half = [for (var i = bottom; i < samples.length; i++) i];
  } else if (state == RepState.descending) {
    half = [for (var i = 0; i <= bottom; i++) i];
  } else {
    return samples[0].points;
  }
  var best = half.first;
  for (final i in half) {
    if ((samples[i].angle - angle).abs() <
        (samples[best].angle - angle).abs()) {
      best = i;
    }
  }
  return samples[best].points;
}
