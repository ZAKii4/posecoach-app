/// B3 "Revue Pro": angle of the counting joint on the replayed image and on the ghost at the
/// same phase, and their difference (positive: this repetition is less bent).
library;

import '../core/features.dart';
import '../core/ghost.dart';
import '../core/model.dart';

const _sides = {
  'squat': [(23, 25, 27), (24, 26, 28)],
  'jump_squat': [(23, 25, 27), (24, 26, 28)],
  'dips': [(11, 13, 15), (12, 14, 16)],
};

/// Mean angle of the visible sides, in pixels (null if no side is complete).
double? _angle(Point? Function(int) at, String exercise) {
  final values = <double>[];
  for (final (a, b, c) in _sides[exercise] ?? const <(int, int, int)>[]) {
    final pa = at(a), pb = at(b), pc = at(c);
    if (pa == null || pb == null || pc == null) continue;
    if (jointAngle(pa, pb, pc) case final v?) values.add(v);
  }
  return values.isEmpty ? null : values.reduce((x, y) => x + y) / values.length;
}

double? liveAngle(PoseFrame frame, String exercise, double visibilityMin) =>
    _angle((i) {
      final p = frame.landmarks[i];
      return p.v >= visibilityMin
          ? (x: p.x * frame.width, y: p.y * frame.height)
          : null;
    }, exercise);

double? ghostAngle(List<Pt?>? ghost, PoseFrame frame, String exercise) {
  if (ghost == null) return null;
  return _angle((i) {
    final p = ghost[i];
    return p == null ? null : (x: p.$1 * frame.width, y: p.$2 * frame.height);
  }, exercise);
}

/// This image minus the ghost, in degrees; null if either is unseen.
double? angleGap(
  PoseFrame frame,
  List<Pt?>? ghost,
  String exercise,
  double visibilityMin,
) {
  final live = liveAngle(frame, exercise, visibilityMin);
  final ref = ghostAngle(ghost, frame, exercise);
  return live == null || ref == null ? null : live - ref;
}

/// Colour band of an angle gap against the best repetition: `review.gap_ok_deg` and
/// `review.gap_warn_deg` in thresholds.json. 0 ok, 1 warn, 2 far.
int gapBand(double gapDeg, double okDeg, double warnDeg) {
  final g = gapDeg.abs();
  if (g <= okDeg) return 0;
  if (g <= warnDeg) return 1;
  return 2;
}
