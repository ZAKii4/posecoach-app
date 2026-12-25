/// M4: angles, velocities and positions. Python mirror: `lab/posecoach/features.py`.
library;

import 'dart:math' as math;

import 'model.dart';

/// Position in pixels.
typedef Point = ({double x, double y});

/// Returns null for a hidden point.
typedef PixelReader = Point? Function(int index);

/// name -> (first end, vertex, second end), as BlazePose indices.
const joints = <String, (int, int, int)>{
  'knee_l': (23, 25, 27),
  'knee_r': (24, 26, 28),
  'hip_l': (11, 23, 25),
  'hip_r': (12, 24, 26),
  'elbow_l': (11, 13, 15),
  'elbow_r': (12, 14, 16),
  'shoulder_l': (13, 11, 23),
  'shoulder_r': (14, 12, 24),
};

class Features {
  const Features(this.t, this.angles, this.velocities, this.measures);

  /// Microseconds.
  final int t;

  /// Degrees and degrees per second.
  final Map<String, double?> angles, velocities;

  /// Positions in torso lengths (y downwards), speeds in torsos/s, knee/ankle gap ratio.
  final Map<String, double?> measures;
}

PixelReader pixelReader(PoseFrame frame, double visibilityMin) => (index) {
  final p = frame.landmarks[index];
  // `!(v >= min)` rather than `<`: a NaN visibility must not count as visible.
  if (!(p.v >= visibilityMin)) return null;
  return (x: p.x * frame.width, y: p.y * frame.height);
};

double distance(Point a, Point b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));

/// Hip and shoulder centres. In side view the visible side is used; left and right are
/// never mixed.
({Point hip, Point shoulder})? torsoPoints(PixelReader pixel) {
  final sides = <(Point, Point)>[];
  for (final (hipIndex, shoulderIndex) in const [(23, 11), (24, 12)]) {
    final hip = pixel(hipIndex), shoulder = pixel(shoulderIndex);
    if (hip != null && shoulder != null) sides.add((hip, shoulder));
  }
  if (sides.isEmpty) return null;
  Point centre(Iterable<Point> points) => (
    x: points.fold(0.0, (sum, p) => sum + p.x) / points.length,
    y: points.fold(0.0, (sum, p) => sum + p.y) / points.length,
  );
  return (
    hip: centre(sides.map((s) => s.$1)),
    shoulder: centre(sides.map((s) => s.$2)),
  );
}

/// Angle ABC in degrees. Null if a segment has no length or is not finite.
double? jointAngle(Point a, Point b, Point c) {
  final ux = a.x - b.x, uy = a.y - b.y, wx = c.x - b.x, wy = c.y - b.y;
  final norms = math.sqrt(ux * ux + uy * uy) * math.sqrt(wx * wx + wy * wy);
  if (norms == 0 || !norms.isFinite) return null;
  final cosine = (ux * wx + uy * wy) / norms;
  return math.acos(cosine.clamp(-1.0, 1.0)) * 180 / math.pi;
}

/// Angle between the hip-to-shoulder segment and the upward vertical.
double? trunkAngle(Point hip, Point shoulder) =>
    jointAngle(shoulder, hip, (x: hip.x, y: hip.y - 1));

class FeatureExtractor {
  FeatureExtractor(this.visibilityMin);

  final double visibilityMin;
  Features? _previous;
  double _torso = 0; // longest torso seen: close to the standing length

  /// Pixels per torso length used by the measures (0 before a torso was seen).
  double get torsoLength => _torso;

  void reset() {
    _previous = null;
    _torso = 0;
  }

  Features process(PoseFrame frame) {
    final pixel = pixelReader(frame, visibilityMin);
    final angles = <String, double?>{};
    joints.forEach((name, indices) {
      final a = pixel(indices.$1), b = pixel(indices.$2), c = pixel(indices.$3);
      angles[name] = a == null || b == null || c == null
          ? null
          : jointAngle(a, b, c);
    });
    final torso = torsoPoints(pixel);
    angles['trunk'] = torso == null
        ? null
        : trunkAngle(torso.hip, torso.shoulder);
    for (final (side, knee, ankle) in const [('l', 25, 27), ('r', 26, 28)]) {
      final k = pixel(knee), a = pixel(ankle);
      // Shin tilt from vertical: a proxy of ankle dorsiflexion (lot 3, mobility test).
      angles['shin_$side'] = k == null || a == null ? null : trunkAngle(a, k);
    }

    final velocities = <String, double?>{for (final n in angles.keys) n: null};
    final previous = _previous;
    if (previous != null && frame.t > previous.t) {
      final seconds = (frame.t - previous.t) / 1e6;
      angles.forEach((name, angle) {
        final before = previous.angles[name];
        if (angle != null && before != null) {
          velocities[name] = (angle - before) / seconds;
        }
      });
    }

    final features = Features(
      frame.t,
      angles,
      velocities,
      _measures(pixel, frame.t),
    );
    // A late frame must not become the reference of the next velocity.
    if (previous == null || frame.t > previous.t) _previous = features;
    return features;
  }

  Map<String, double?> _measures(PixelReader pixel, int t) {
    final torso = torsoPoints(pixel);
    if (torso != null) {
      _torso = math.max(_torso, distance(torso.hip, torso.shoulder));
    }
    final leftAnkle = pixel(27), rightAnkle = pixel(28);
    final leftKnee = pixel(25), rightKnee = pixel(26);
    final measures = <String, double?>{
      'hip_y': null,
      'shoulder_y': null,
      'ankle_y': null,
      'hip_vy': null,
      'shoulder_vy': null,
      'knee_ankle_ratio': null,
      'hip_x': null,
      'shoulder_x': null,
      'ankle_x': null,
      'wrist_shoulder': null,
      'torso_px': null,
    };
    if (leftAnkle != null &&
        rightAnkle != null &&
        leftKnee != null &&
        rightKnee != null) {
      final gap = (leftAnkle.x - rightAnkle.x).abs();
      if (gap > 0) {
        measures['knee_ankle_ratio'] = (leftKnee.x - rightKnee.x).abs() / gap;
      }
    }
    if (_torso == 0) return measures;
    measures['torso_px'] = _torso;
    final ankles = [leftAnkle, rightAnkle].nonNulls.toList();
    if (ankles.isNotEmpty) {
      measures['ankle_x'] =
          ankles.map((p) => p.x).reduce((a, b) => a + b) /
          ankles.length /
          _torso;
      measures['ankle_y'] =
          ankles.map((p) => p.y).reduce((a, b) => a + b) /
          ankles.length /
          _torso;
    }
    if (torso == null) return measures;
    final wrists = [pixel(15), pixel(16)].nonNulls.toList();
    if (wrists.isNotEmpty) {
      // Lot 3, chair stand test: arms crossed on the chest keep the wrists near the shoulders.
      measures['wrist_shoulder'] =
          wrists
              .map((w) => distance(w, torso.shoulder))
              .reduce((a, b) => a + b) /
          wrists.length /
          _torso;
    }
    measures['hip_x'] = torso.hip.x / _torso;
    measures['shoulder_x'] = torso.shoulder.x / _torso;
    measures['hip_y'] = torso.hip.y / _torso;
    measures['shoulder_y'] = torso.shoulder.y / _torso;
    final previous = _previous;
    if (previous != null && t > previous.t) {
      final seconds = (t - previous.t) / 1e6;
      for (final name in const ['hip', 'shoulder']) {
        final before = previous.measures['${name}_y'];
        if (before != null) {
          measures['${name}_vy'] = (measures['${name}_y']! - before) / seconds;
        }
      }
    }
    return measures;
  }
}
