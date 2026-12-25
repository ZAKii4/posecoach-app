/// Studio AR skeleton: tapered bones with a soft halo, the far side dimmed in a profile view,
/// hollow joint rings (the counting joint takes its live colour), a comet trail for the
/// shoulders and a green ripple when a clean repetition is counted.
/// Geometry helpers are pure functions, tested in skeleton_painter_test.dart.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../core/model.dart';

/// Pairs of BlazePose indices joined on screen: arms, trunk, legs and feet.
const skeletonBones = <(int, int)>[
  (11, 12), (11, 13), (13, 15), (12, 14), (14, 16), //
  (11, 23), (12, 24), (23, 24), //
  (23, 25), (25, 27), (24, 26), (26, 28), //
  (27, 29), (29, 31), (27, 31), (28, 30), (30, 32), (28, 32),
];

/// Joints drawn as rings: shoulders, elbows, wrists, hips, knees, ankles.
const keyJoints = [11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28];

const _boneColour = Color(0xFF00E5A8);
const _ghostColour = Color(0xFF40C4FF);
const _trailColour = Color(0xFFFFD54F);
const _flashColour = Color(0xFF00E676);

Offset toCanvas(Landmark point, Size size) =>
    Offset(point.x * size.width, point.y * size.height);

List<(int, int)> visibleBones(List<Landmark> landmarks, double visibilityMin) =>
    [
      for (final (a, b) in skeletonBones)
        if (landmarks[a].v >= visibilityMin && landmarks[b].v >= visibilityMin)
          (a, b),
    ];

enum BodySide { left, right }

/// BlazePose numbers the left side odd, the right side even (from 11 on); a bone across the
/// body (shoulders, hips) has no side.
BodySide? boneSide((int, int) bone) {
  final (a, b) = bone;
  if (a.isOdd && b.isOdd) return BodySide.left;
  if (a.isEven && b.isEven) return BodySide.right;
  return null;
}

/// The side nearer to the camera: the one the estimator sees better (summed visibility of the
/// limb chain). Null when both are seen equally, as in a face view.
BodySide? nearSide(List<Landmark> landmarks) {
  var left = 0.0, right = 0.0;
  for (final i in const [11, 13, 15, 23, 25, 27]) {
    left += landmarks[i].v;
    right += landmarks[i + 1].v;
  }
  if (left == right) return null;
  return left > right ? BodySide.left : BodySide.right;
}

/// Bone thickness in pixels from the image torso length (shoulders to hips), so the skeleton
/// keeps its proportions near and far from the phone.
double boneWidth(List<Landmark> landmarks, Size size) {
  Offset mid(int a, int b) =>
      (toCanvas(landmarks[a], size) + toCanvas(landmarks[b], size)) / 2;
  final torso = (mid(11, 12) - mid(23, 24)).distance;
  return (torso * 0.05).clamp(3.0, 12.0);
}

/// The four corners of a bone that narrows from [wa] at [a] to [wb] at [b].
List<Offset> taperQuad(Offset a, Offset b, double wa, double wb) {
  final d = b - a;
  final length = d.distance;
  if (length == 0) return [a, a, b, b];
  final n = Offset(-d.dy / length, d.dx / length);
  return [
    a + n * (wa / 2),
    b + n * (wb / 2),
    b - n * (wb / 2),
    a - n * (wa / 2),
  ];
}

/// Comet trail: width and opacity grow from the oldest point (index 0) to the newest.
List<({double width, double alpha})> cometStyle(int points) => [
  for (var i = 1; i < points; i++)
    (width: 1 + 5 * i / (points - 1), alpha: 0.08 + 0.92 * i / (points - 1)),
];

/// Draws the skeleton over the camera preview, which shows the analyzed buffer.
class SkeletonPainter extends CustomPainter {
  SkeletonPainter(
    this.frame,
    this.visibilityMin, {
    this.ghost,
    this.trail,
    this.highlight,
    this.flash = 0,
    this.mirror = false,
  });

  /// Front camera: drawn reflected, over a preview that is a mirror image.
  final bool mirror;

  /// F5: shoulder path of the last repetition, as fractions of the image.
  final List<(double, double)>? trail;

  /// V4: reference skeleton as fractions of the image, drawn under the live one.
  final List<(double, double)?>? ghost;
  final PoseFrame? frame;
  final double visibilityMin;

  /// The counting joint and its live colour (red → amber → green toward the target depth).
  final (int, Color)? highlight;

  /// Rep flash, 0 (none) to 1 (finished): a green ripple around the highlighted joint.
  final double flash;

  static final _fill = Paint()..isAntiAlias = true;
  static final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  static final _path = Path();

  @override
  void paint(Canvas canvas, Size size) {
    if (!mirror) return _paint(canvas, size);
    canvas
      ..save()
      ..translate(size.width, 0)
      ..scale(-1, 1);
    _paint(canvas, size);
    canvas.restore();
  }

  void _paint(Canvas canvas, Size size) {
    _paintGhost(canvas, size);
    _paintTrail(canvas, size);
    final landmarks = frame?.landmarks;
    if (landmarks == null) return;
    final width = boneWidth(landmarks, size);
    final near = nearSide(landmarks);
    final bones = visibleBones(landmarks, visibilityMin);
    // Far bones first, so the near limbs are drawn on top.
    for (final pass in [false, true]) {
      for (final bone in bones) {
        final side = boneSide(bone);
        final far = near != null && side != null && side != near;
        if (far == pass) continue;
        _bone(canvas, size, landmarks, bone, width, far);
      }
    }
    for (final i in keyJoints) {
      if (landmarks[i].v < visibilityMin) continue;
      final side = i.isOdd ? BodySide.left : BodySide.right;
      final far = near != null && side != near;
      _joint(canvas, toCanvas(landmarks[i], size), width, far, null);
    }
    if (highlight case (final i, final colour)
        when landmarks[i].v >= visibilityMin) {
      final at = toCanvas(landmarks[i], size);
      _joint(canvas, at, width, false, colour);
      if (flash > 0 && flash < 1) {
        _stroke
          ..color = _flashColour.withValues(alpha: (1 - flash) * 0.9)
          ..strokeWidth = 4 * (1 - flash) + 1;
        canvas.drawCircle(at, width * 2 + 46 * flash, _stroke);
      }
    }
  }

  void _bone(
    Canvas canvas,
    Size size,
    List<Landmark> landmarks,
    (int, int) bone,
    double width,
    bool far,
  ) {
    final a = toCanvas(landmarks[bone.$1], size);
    final b = toCanvas(landmarks[bone.$2], size);
    final scale = far ? 0.7 : 1.0;
    final alpha = far ? 0.45 : 1.0;
    // Halo: a wide, very translucent stroke.
    _stroke
      ..color = _boneColour.withValues(alpha: 0.16 * alpha)
      ..strokeWidth = width * 2.6 * scale;
    canvas.drawLine(a, b, _stroke);
    // Core: tapered from the proximal joint, with round ends.
    final quad = taperQuad(a, b, width * scale, width * 0.7 * scale);
    _path
      ..reset()
      ..addPolygon(quad, true);
    _fill.color = _boneColour.withValues(alpha: 0.95 * alpha);
    canvas.drawPath(_path, _fill);
    canvas.drawCircle(a, width * scale / 2, _fill);
    canvas.drawCircle(b, width * 0.35 * scale, _fill);
  }

  void _joint(Canvas canvas, Offset at, double width, bool far, Color? live) {
    final r = width * (live == null ? 1.1 : 1.6);
    final colour = live ?? const Color(0xFFFFFFFF);
    final alpha = far ? 0.45 : 1.0;
    _fill.color = const Color(0xCC0B0F14).withValues(alpha: 0.8 * alpha);
    canvas.drawCircle(at, r, _fill);
    _stroke
      ..color = colour.withValues(alpha: alpha)
      ..strokeWidth = live == null ? 2 : 3.5;
    canvas.drawCircle(at, r, _stroke);
    _fill.color = colour.withValues(alpha: alpha);
    canvas.drawCircle(at, math.max(1.5, r * 0.32), _fill);
  }

  void _paintGhost(Canvas canvas, Size size) {
    final reference = ghost;
    if (reference == null) return;
    _stroke
      ..color = _ghostColour.withValues(alpha: 0.5)
      ..strokeWidth = 5;
    Offset? at(int i) {
      final p = reference[i];
      return p == null ? null : Offset(p.$1 * size.width, p.$2 * size.height);
    }

    for (final (a, b) in skeletonBones) {
      final from = at(a), to = at(b);
      if (from != null && to != null) canvas.drawLine(from, to, _stroke);
    }
  }

  void _paintTrail(Canvas canvas, Size size) {
    final path = trail;
    if (path == null || path.length < 2) return;
    final styles = cometStyle(path.length);
    for (var i = 1; i < path.length; i++) {
      final (x0, y0) = path[i - 1];
      final (x1, y1) = path[i];
      _stroke
        ..color = _trailColour.withValues(alpha: styles[i - 1].alpha)
        ..strokeWidth = styles[i - 1].width;
      canvas.drawLine(
        Offset(x0 * size.width, y0 * size.height),
        Offset(x1 * size.width, y1 * size.height),
        _stroke,
      );
    }
  }

  @override
  bool shouldRepaint(SkeletonPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.ghost != ghost ||
      oldDelegate.trail != trail ||
      oldDelegate.highlight != highlight ||
      oldDelegate.flash != flash ||
      oldDelegate.mirror != mirror;
}
