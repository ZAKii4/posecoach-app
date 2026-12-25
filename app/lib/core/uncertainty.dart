/// R6 (D3): first-order error propagation (analytical Jacobian) for 2D joint angles.
/// Mirror of `lab/posecoach/uncertainty.py` (verified against Monte-Carlo in Python).
library;

import 'dart:math' as math;

import 'model.dart';
import 'thresholds.dart';

/// Analytical 1-sigma uncertainty (degrees) of angle ABC; null if any point is hidden/degenerate.
double? angleUncertaintyDeg(
  PoseFrame frame,
  int aIdx,
  int bIdx,
  int cIdx,
  Thresholds thresholds,
) {
  final vmin = thresholds.visibilityMin;
  final noiseNorm = thresholds.value('uncertainty', 'pixel_noise_norm');
  final vFloor = thresholds.value('uncertainty', 'visibility_floor');

  final pts = <(double, double, double, double)>[];
  for (final idx in [aIdx, bIdx, cIdx]) {
    final lm = frame.landmarks[idx];
    if (!(lm.v >= vmin) || !lm.x.isFinite || !lm.y.isFinite) return null;
    final w = math.max(lm.v, vFloor);
    pts.add((
      lm.x * frame.width,
      lm.y * frame.height,
      noiseNorm * frame.width / w,
      noiseNorm * frame.height / w,
    ));
  }

  final (ax, ay, sax, say) = pts[0];
  final (bx, by, sbx, sby) = pts[1];
  final (cx, cy, scx, scy) = pts[2];
  final ux = ax - bx, uy = ay - by;
  final vx = cx - bx, vy = cy - by;
  final u2 = ux * ux + uy * uy;
  final v2 = vx * vx + vy * vy;
  if (u2 <= 1e-9 || v2 <= 1e-9) return null;

  final gax = uy / u2, gay = -ux / u2;
  final gcx = -vy / v2, gcy = vx / v2;
  final gbx = -(gax + gcx), gby = -(gay + gcy);

  final varRad =
      (gax * sax) * (gax * sax) +
      (gay * say) * (gay * say) +
      (gbx * sbx) * (gbx * sbx) +
      (gby * sby) * (gby * sby) +
      (gcx * scx) * (gcx * scx) +
      (gcy * scy) * (gcy * scy);
  return math.sqrt(varRad) * 180 / math.pi;
}
