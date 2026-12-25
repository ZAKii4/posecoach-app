/// A5: 2D biomechanics from the skeleton: centre of mass (Winter segments), balance over the
/// feet, symmetry. Mirror of `lab/posecoach/biomech.py` (full description there).
/// Concept: docs/concepts/12-biomecanique-2d.md.
library;

import 'dart:math' as math;

import '../core/features.dart';
import '../core/model.dart';
import '../core/thresholds.dart';

typedef Segment = (String name, List<int> proximal, List<int> distal);

final List<Segment> segments = [
  ('head', [7, 8], [7, 8]),
  ('trunk', [23, 24], [11, 12]),
  for (final side in [0, 1])
    for (final (name, a, b) in const [
      ('upper_arm', 11, 13),
      ('forearm', 13, 15),
      ('hand', 15, 19),
      ('thigh', 23, 25),
      ('leg', 25, 27),
      ('foot', 27, 31),
    ])
      (name, [a + side], [b + side]),
];

/// Heels and foot indices: the base of support seen in the image.
const feet = [29, 30, 31, 32];

Point? _pixel(PoseFrame frame, int index, double visibilityMin) {
  final p = frame.landmarks[index];
  if (!(p.v >= visibilityMin) || !p.x.isFinite || !p.y.isFinite) return null;
  return (x: p.x * frame.width, y: p.y * frame.height);
}

Point? _middle(PoseFrame frame, List<int> indices, double visibilityMin) {
  var x = 0.0, y = 0.0;
  for (final i in indices) {
    final p = _pixel(frame, i, visibilityMin);
    if (p == null) return null;
    x += p.x;
    y += p.y;
  }
  return (x: x / indices.length, y: y / indices.length);
}

/// Whole-body centre of mass in pixels, or null if any segment endpoint is hidden.
Point? centreOfMass(PoseFrame frame, Thresholds thresholds) {
  final table =
      (thresholds.data['biomech'] as Map<String, dynamic>)['segments']
          as Map<String, dynamic>;
  final vmin = thresholds.visibilityMin;
  var x = 0.0, y = 0.0;
  for (final (name, proximal, distal) in segments) {
    final start = _middle(frame, proximal, vmin);
    final end = _middle(frame, distal, vmin);
    if (start == null || end == null) return null;
    final row = table[name] as List;
    final mass = (row[0] as num).toDouble(), ratio = (row[1] as num).toDouble();
    x += mass * (start.x + ratio * (end.x - start.x));
    y += mass * (start.y + ratio * (end.y - start.y));
  }
  return (x: x, y: y);
}

/// 0 in the middle of the feet, +-1 on their edges, beyond 1 outside; null if a foot is hidden.
double? baseRatio(PoseFrame frame, Point com, double visibilityMin) {
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final i in feet) {
    final p = _pixel(frame, i, visibilityMin);
    if (p == null) return null;
    lo = math.min(lo, p.x);
    hi = math.max(hi, p.x);
  }
  if (hi <= lo) return null;
  return (com.x - (lo + hi) / 2) / ((hi - lo) / 2);
}

/// Angle of the left-right line from horizontal, positive when the right point is lower.
double? tiltDeg(PoseFrame frame, int left, int right, double visibilityMin) {
  final a = _pixel(frame, left, visibilityMin);
  final b = _pixel(frame, right, visibilityMin);
  if (a == null || b == null) return null;
  return math.atan2(b.y - a.y, (b.x - a.x).abs()) * 180 / math.pi;
}

/// |left - right| knee angle, null unless both knees are seen.
double? kneeDifference(Features features) {
  final l = features.angles['knee_l'], r = features.angles['knee_r'];
  return l == null || r == null ? null : (l - r).abs();
}
