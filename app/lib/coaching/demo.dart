/// Lot 2, F7: an animated demonstration of each exercise, seen from the side.
///
/// A stick figure of fixed segment lengths (shin and thigh 110 px, torso 150 px, upper arm 75 px,
/// forearm 70 px) in a 480 x 640 image, at 25 images per second. Its targets come from
/// thresholds.json, so the demonstration always matches what the app asks for: the counting angle
/// goes 15 degrees below `angle_down`, the trunk leans to 60 % of `trunk_max`. The jump follows a
/// parabola with 0.4 s of flight (h = g T^2 / 8 = 0.196 m, 300 px per metre: torso 150 px = 0.5 m).
/// No recording of a person is used. Concept: docs/vision/F7-demonstration.md.
library;

import 'dart:math' as math;

import '../core/model.dart';
import '../core/thresholds.dart';

const _width = 480, _height = 640, _fps = 25;
const _shin = 110.0,
    _thigh = 110.0,
    _torso = 150.0,
    _upperArm = 75.0,
    _forearm = 70.0;
const _flightS = 0.4, _gravity = 9.80665, _pxPerM = _torso / 0.5;

typedef _P = (double, double);

double _rad(double deg) => deg * math.pi / 180;
_P _add(_P a, _P b, [double k = 1]) => (a.$1 + k * b.$1, a.$2 + k * b.$2);

/// [v] turned by [deg] degrees (y downwards: positive turns clockwise on screen).
_P _turn(_P v, double deg) {
  final c = math.cos(_rad(deg)), s = math.sin(_rad(deg));
  return (v.$1 * c - v.$2 * s, v.$1 * s + v.$2 * c);
}

/// Smooth 0 -> 1.
double _ease(double u) => (1 - math.cos(math.pi * u.clamp(0, 1))) / 2;

/// Head, hands and feet from the main joints; the figure faces right (+x).
List<Landmark> _body(
  _P shoulder,
  _P elbow,
  _P wrist,
  _P hip,
  _P knee,
  _P ankle,
) {
  final dx = shoulder.$1 - hip.$1, dy = shoulder.$2 - hip.$2;
  final n = math.sqrt(dx * dx + dy * dy);
  final head = _add(_add(shoulder, (dx / n, dy / n), 35), (8, 0));
  final points = List<_P>.filled(33, head);
  points[0] = _add(head, (14, 2)); // nose
  for (final i in const [1, 2, 3, 4, 5, 6]) {
    points[i] = _add(head, (8, -4)); // eyes
  }
  points[7] = points[8] = _add(head, (-4, 0)); // ears
  points[9] = points[10] = _add(head, (10, 8)); // mouth
  points[11] = points[12] = shoulder;
  points[13] = points[14] = elbow;
  points[15] = points[16] = wrist;
  for (final i in const [17, 18, 19, 20, 21, 22]) {
    points[i] = _add(wrist, (6, 4)); // hands
  }
  points[23] = points[24] = hip;
  points[25] = points[26] = knee;
  points[27] = points[28] = ankle;
  points[29] = points[30] = _add(ankle, (-14, 6)); // heels
  points[31] = points[32] = _add(ankle, (34, 8)); // toes
  return [for (final (x, y) in points) Landmark(x / _width, y / _height, 0, 1)];
}

/// Standing on fixed ankles: knee angle [knee], shin forward by [shin] degrees, trunk lean,
/// arms raised forward by [arms] degrees, whole body lifted by [lift] pixels.
List<Landmark> _legs(
  double knee,
  double shin,
  double lean,
  double arms,
  double lift,
) {
  final ankle = (220.0, 560.0 - lift);
  final kneePoint = _add(ankle, (
    math.sin(_rad(shin)),
    -math.cos(_rad(shin)),
  ), _shin);
  final down = (-math.sin(_rad(shin)), math.cos(_rad(shin))); // knee -> ankle
  final a = _add(kneePoint, _turn(down, knee), _thigh);
  final b = _add(kneePoint, _turn(down, -knee), _thigh);
  final hip = a.$1 < b.$1 ? a : b; // the hip is behind the knee
  final shoulder = _add(hip, (
    math.sin(_rad(lean)),
    -math.cos(_rad(lean)),
  ), _torso);
  final elbow = _add(shoulder, (
    math.sin(_rad(arms)),
    math.cos(_rad(arms)),
  ), _upperArm);
  final wrist = _add(elbow, (
    math.sin(_rad(arms + 10)),
    math.cos(_rad(arms + 10)),
  ), _forearm);
  return _body(shoulder, elbow, wrist, hip, kneePoint, ankle);
}

/// Hands fixed on parallel bars, forearms vertical, elbow angle [elbow].
List<Landmark> _dip(double elbow, double lean) {
  const wrist = (250.0, 330.0);
  final elbowPoint = _add(wrist, (0, -1), _forearm);
  final shoulder = _add(elbowPoint, (
    math.sin(_rad(elbow)),
    math.cos(_rad(elbow)),
  ), _upperArm);
  final hip = _add(shoulder, (
    -math.sin(_rad(lean)),
    math.cos(_rad(lean)),
  ), _torso);
  final knee = _add(hip, (math.sin(_rad(15)), math.cos(_rad(15))), _thigh);
  final ankle = _add(knee, (-math.sin(_rad(70)), math.cos(_rad(70))), _shin);
  return _body(shoulder, elbowPoint, wrist, hip, knee, ankle);
}

/// [reps] repetitions with 1 s standing still before, between and after; empty for an
/// exercise without a demonstration.
List<PoseFrame> demoFrames(
  String exercise,
  Thresholds thresholds, {
  int reps = 3,
}) {
  if (!const {'squat', 'dips', 'jump_squat'}.contains(exercise)) {
    return const [];
  }
  const top = 175.0;
  final bottom = thresholds.value(exercise, 'angle_down') - 15;
  final lean =
      0.6 *
      thresholds.value(exercise == 'dips' ? 'dips' : 'squat', 'trunk_max');
  final frames = <PoseFrame>[];
  var t = 0;
  void add(List<Landmark> pose) {
    frames.add(PoseFrame(t, pose, _width, _height));
    t += 1000000 ~/ _fps;
  }

  /// [seconds] of images, [pose] given the progress u in [0, 1].
  void phase(double seconds, List<Landmark> Function(double u) pose) {
    final n = (seconds * _fps).round();
    for (var i = 0; i < n; i++) {
      add(pose(n == 1 ? 1 : i / (n - 1)));
    }
  }

  List<Landmark> squatAt(double s, [double lift = 0, double? knee]) =>
      _legs(knee ?? top - s * (top - bottom), 30 * s, lean * s, 80 * s, lift);
  List<Landmark> dipAt(double s) =>
      _dip(top - s * (top - bottom), 10 + (lean - 10) * s);

  final stand = exercise == 'dips' ? dipAt(0) : squatAt(0);
  phase(1, (_) => stand);
  for (var r = 0; r < reps; r++) {
    switch (exercise) {
      case 'squat':
        phase(1.2, (u) => squatAt(_ease(u)));
        phase(0.3, (_) => squatAt(1));
        phase(1.0, (u) => squatAt(1 - _ease(u)));
      case 'dips':
        phase(1.0, (u) => dipAt(_ease(u)));
        phase(0.3, (_) => dipAt(1));
        phase(1.0, (u) => dipAt(1 - _ease(u)));
      case 'jump_squat':
        final peak = _gravity * _flightS * _flightS / 8 * _pxPerM;
        phase(0.6, (u) => squatAt(_ease(u)));
        phase(0.3, (u) => squatAt(1 - _ease(u)));
        // Ballistic flight: lift(u) = 4 h u (1 - u), legs straight. From the last image on the
        // ground to the first one back on it: _flightS * _fps intervals, so one image fewer in the air.
        final intervals = (_flightS * _fps).round();
        for (var i = 1; i < intervals; i++) {
          final u = i / intervals;
          add(squatAt(0, 4 * peak * u * (1 - u), 178));
        }
        // Soft landing: the knees bend to 125 degrees, then stand up.
        phase(0.25, (u) => squatAt(0, 0, 178 - 53 * _ease(u)));
        phase(0.5, (u) => squatAt(0, 0, 125 + 50 * _ease(u)));
    }
    phase(1, (_) => stand);
  }
  return frames;
}
