/// B1: what the augmented skeleton shows, as pure functions (painted by SkeletonPainter).
/// - an arc on the counting joint, coloured from red (standing) through amber to green (depth
///   reached), and an arc on the trunk coloured by its lean against the posture limit;
/// - a depth gauge (0 standing, 1 target depth);
/// - the centre of mass and whether it stays over the feet;
/// - a placement frame that turns green, then a hands-free countdown.
/// Values come from `overlay`, the exercise sections and `biomech` in config/thresholds.json.
library;

import 'dart:math' as math;
import 'dart:ui' show Color, Offset;

import '../coaching/biomech.dart';
import '../core/features.dart';
import '../core/image_quality.dart';
import '../core/model.dart';
import '../core/thresholds.dart';

const red = Color(0xFFFF5252),
    amber = Color(0xFFFFC400),
    green = Color(0xFF00E676);

/// Counting joint of each exercise as (first end, vertex, second end) per side.
const _joints = {
  'squat': [(23, 25, 27), (24, 26, 28)],
  'jump_squat': [(23, 25, 27), (24, 26, 28)],
  'dips': [(11, 13, 15), (12, 14, 16)],
};

/// 0 standing (angle_up or more), 1 at the target depth (angle_down or less).
double? depthProgress(Thresholds t, String exercise, double? angle) {
  if (angle == null) return null;
  final up = t.value(exercise, 'angle_up'),
      down = t.value(exercise, 'angle_down');
  return ((up - angle) / (up - down)).clamp(0.0, 1.0);
}

/// Red at 0, amber at `overlay.amber_progress`, green at 1 (linear in between).
Color progressColor(Thresholds t, double p) {
  final mid = t.value('overlay', 'amber_progress');
  return p <= mid
      ? Color.lerp(red, amber, p / mid)!
      : Color.lerp(amber, green, (p - mid) / (1 - mid))!;
}

/// Trunk lean against the exercise limit: green below `trunk_amber_ratio`, amber up to the
/// limit, red beyond; null for an exercise without a trunk limit.
Color? trunkColor(Thresholds t, String exercise, double? trunk) {
  final section = t.data[exercise] as Map<String, dynamic>?;
  final limit = (section?['trunk_max'] as num?)?.toDouble();
  if (limit == null || trunk == null) return null;
  final ratio = trunk / limit;
  if (ratio > 1) return red;
  return ratio < t.value('overlay', 'trunk_amber_ratio') ? green : amber;
}

/// Arc drawn at a joint, in canvas pixels: from one segment to the other.
class JointArc {
  const JointArc(
    this.centre,
    this.radius,
    this.start,
    this.sweep,
    this.degrees, [
    this.indices,
  ]);
  final Offset centre;
  final double radius, start, sweep;

  /// Interior angle of the joint in the image, in degrees.
  final double degrees;

  /// Landmark indices (A, vertex B, C) of the drawn joint, for uncertainty propagation (D3).
  final (int, int, int)? indices;
}

/// The arc of the better-seen side of the counting joint; null if neither side is visible.
JointArc? jointArc(
  PoseFrame frame,
  String exercise,
  double visibilityMin,
  double radiusRatio,
  double canvasWidth,
  double canvasHeight,
) {
  final sides = _joints[exercise];
  if (sides == null) return null;
  (int, int, int)? best;
  var bestScore = -1.0;
  for (final side in sides) {
    final points = [side.$1, side.$2, side.$3].map((i) => frame.landmarks[i]);
    if (points.any((p) => !(p.v >= visibilityMin))) continue;
    final score = points.fold(0.0, (s, p) => s + p.v);
    if (score > bestScore) {
      best = side;
      bestScore = score;
    }
  }
  if (best == null) return null;
  Offset at(int i) => Offset(
    frame.landmarks[i].x * canvasWidth,
    frame.landmarks[i].y * canvasHeight,
  );
  final a = at(best.$1), b = at(best.$2), c = at(best.$3);
  final u = a - b, v = c - b;
  if (u.distance == 0 || v.distance == 0) return null;
  final start = math.atan2(u.dy, u.dx);
  var sweep = math.atan2(v.dy, v.dx) - start;
  // Always the interior angle: between -pi and pi.
  while (sweep > math.pi) {
    sweep -= 2 * math.pi;
  }
  while (sweep < -math.pi) {
    sweep += 2 * math.pi;
  }
  final radius = radiusRatio * math.min(u.distance, v.distance);
  // The arc follows the canvas, but the angle written is the one of the image: on a canvas
  // of other proportions the drawn angle would be wrong.
  Point pixel(int i) => (
    x: frame.landmarks[i].x * frame.width,
    y: frame.landmarks[i].y * frame.height,
  );
  final degrees = jointAngle(pixel(best.$1), pixel(best.$2), pixel(best.$3));
  if (degrees == null) return null;
  return JointArc(b, radius, start, sweep, degrees, best);
}

/// Centre of mass as a fraction of the image, and its position over the feet (null if unseen).
({Offset point, double? overFeet})? centreOfMassOverlay(
  PoseFrame frame,
  Thresholds t,
) {
  final com = centreOfMass(frame, t);
  if (com == null) return null;
  return (
    point: Offset(com.x / frame.width, com.y / frame.height),
    overFeet: baseRatio(frame, com, t.visibilityMin),
  );
}

enum PlacementPhase { searching, placed, countdown, go }

/// Placement frame then hands-free countdown: the whole body must stay in the frame for
/// `placement_hold_s`, then `countdown_s` seconds are counted; leaving the frame before "go"
/// starts again. After "go" nothing changes any more.
class PlacementGuide {
  /// [countdownS] overrides `overlay.countdown_s` (user setting).
  PlacementGuide(this.t, {num? countdownS})
    : _holdUs = t.value('overlay', 'placement_hold_s') * 1e6,
      _countUs = (countdownS ?? t.value('overlay', 'countdown_s')) * 1e6;

  final Thresholds t;
  final double _holdUs, _countUs;
  int? _since;
  PlacementPhase phase = PlacementPhase.searching;

  /// Whole seconds left in the countdown (3, 2, 1), null outside it.
  int? remaining;

  /// [framing]: what the exercise and the view need; null: the whole body (auto mode).
  PlacementPhase update(PoseFrame? frame, int tUs, {Framing? framing}) {
    if (phase == PlacementPhase.go) return phase;
    final inside =
        frame != null &&
        (framing?.ok ??
            framingOk(
              frame.landmarks,
              t.visibilityMin,
              t.value('quality', 'framing_margin'),
            ));
    if (!inside) {
      _since = null;
      remaining = null;
      return phase = PlacementPhase.searching;
    }
    _since ??= tUs;
    final elapsed = tUs - _since!;
    if (elapsed < _holdUs) {
      remaining = null;
      return phase = PlacementPhase.placed;
    }
    final left = _countUs - (elapsed - _holdUs);
    if (left <= 0) {
      remaining = null;
      return phase = PlacementPhase.go;
    }
    remaining = (left / 1e6).ceil();
    return phase = PlacementPhase.countdown;
  }
}

enum FrameEdge { left, top, right, bottom }

/// Edges of the placement frame to highlight: where the missing part of the body should come
/// back in. Feet and knees: bottom; shoulders: top; off centre: both sides; arms: none (they
/// are more often hidden by the body than out of the image).
Set<FrameEdge> missingEdges(Framing? framing) {
  if (framing == null || framing.ok) return const {};
  if (framing.offCentre) return const {FrameEdge.left, FrameEdge.right};
  return {
    if (framing.missing.contains('shoulder')) FrameEdge.top,
    if (framing.missing.contains('ankle') || framing.missing.contains('knee'))
      FrameEdge.bottom,
  };
}

/// When to say a framing advice aloud: the person is 3 m away and may not read the screen.
/// Said once the same advice has held for `overlay.framing_voice_s`, then every other such
/// period while it lasts; a new advice starts over.
class FramingVoice {
  FramingVoice(Thresholds t)
    : _everyUs = t.value('overlay', 'framing_voice_s') * 1e6;

  final double _everyUs;
  String? _advice;
  int _since = 0;

  /// The sentence to say now, or null.
  String? update(String? advice, int tUs) {
    if (advice != _advice) {
      _advice = advice;
      _since = tUs;
      return null;
    }
    if (advice == null || tUs - _since < _everyUs) return null;
    _since = tUs + _everyUs.round();
    return advice;
  }
}
