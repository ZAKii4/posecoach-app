/// E6: short simulated scenes for "Comprendre la détection". A stick figure drawn by formulas
/// (no recording of a person), given to the real [FallDetector]: what the screen shows is what
/// the detector does, never a scripted answer.
library;

import 'dart:math' as math;

import '../core/model.dart';
import '../core/thresholds.dart';
import 'fall_detector.dart';

const sceneWidth = 640, sceneHeight = 480, _fps = 25;

/// Pixels: shin and thigh, torso, arm, neck to nose.
const _leg = 85.0, _torso = 115.0, _arm = 95.0, _head = 32.0;

/// Angles from the vertical in degrees, positive towards the right of the image.
class _Pose {
  const _Pose(this.t, this.shin, this.thigh, this.trunk, {this.arm = 175});

  /// Seconds at which this pose is reached.
  final double t;
  final double shin, thigh, trunk, arm;
}

class FallScene {
  const FallScene._(
    this.title,
    this.lesson,
    this._poses, {
    this.falling = false,
  });

  final String title;

  /// What the scene teaches, said after it has played.
  final String lesson;
  final List<_Pose> _poses;

  /// True: the second move speeds up like a free fall instead of easing in and out.
  final bool falling;

  double get seconds => _poses.last.t;

  static const all = [
    FallScene._(
      'S’asseoir',
      'Le bassin descend, mais lentement : la vitesse reste sous le seuil. Aucune étape '
          'suivante n’est même regardée.',
      [
        _Pose(0, 0, 0, 2),
        _Pose(1, 0, 0, 2),
        _Pose(2.6, 8, -88, 14, arm: 120),
        _Pose(5, 8, -88, 4, arm: 120),
      ],
    ),
    FallScene._(
      'S’allonger doucement',
      'À la fin, le tronc est à l’horizontale comme après une chute. Sans impact avant, '
          'le détecteur ne s’inquiète pas : c’est tout l’intérêt des deux étapes.',
      [
        _Pose(0, 0, 0, 2),
        _Pose(1, 0, 0, 2),
        _Pose(3.2, 55, -80, 20, arm: 120),
        _Pose(5.6, 88, 92, 88, arm: 95),
        _Pose(8, 88, 92, 88, arm: 95),
      ],
    ),
    FallScene._(
      'Chute sans se relever',
      'Vitesse au-dessus du seuil, puis corps allongé, puis immobile : l’alerte part '
          'après le délai de confirmation.',
      [
        _Pose(0, 0, 0, 2),
        _Pose(1.5, 0, 0, 2),
        _Pose(1.95, 50, -60, 20, arm: 120), // the knees give way
        _Pose(2.45, 84, 88, 90, arm: 60), // then the body topples
        _Pose(9.5, 84, 88, 90, arm: 60),
      ],
      falling: true,
    ),
    FallScene._(
      'Chute, puis se relever',
      'La chute est bien vue, mais la personne se redresse pendant la confirmation : '
          'l’alerte est annulée toute seule.',
      [
        _Pose(0, 0, 0, 2),
        _Pose(1.5, 0, 0, 2),
        _Pose(1.95, 50, -60, 20, arm: 120), // the knees give way
        _Pose(2.45, 84, 88, 90, arm: 60), // then the body topples
        _Pose(4.5, 84, 88, 90, arm: 60),
        _Pose(6.3, 20, -75, 25, arm: 120),
        _Pose(7.5, 0, 0, 2),
        _Pose(9.5, 0, 0, 2),
      ],
      falling: true,
    ),
  ];

  List<PoseFrame> frames() => [
    for (var i = 0; i <= (seconds * _fps).round(); i++) _frame(i / _fps, i),
  ];

  PoseFrame _frame(double t, int i) {
    var k = 1;
    while (k < _poses.length - 1 && t > _poses[k].t) {
      k++;
    }
    final a = _poses[k - 1], b = _poses[k];
    final u = ((t - a.t) / (b.t - a.t)).clamp(0.0, 1.0);
    final share = falling && k == 2 ? u * u : (1 - math.cos(math.pi * u)) / 2;
    double mix(double x, double y) => x + (y - x) * share;
    return PoseFrame(
      (t * 1e6).round(),
      _body(
        mix(a.shin, b.shin),
        mix(a.thigh, b.thigh),
        mix(a.trunk, b.trunk),
        mix(a.arm, b.arm),
      ),
      sceneWidth,
      sceneHeight,
    );
  }
}

List<Landmark> _body(double shin, double thigh, double trunk, double arm) {
  (double, double) from((double, double) p, double length, double degrees) {
    final a = degrees * math.pi / 180;
    return (p.$1 + length * math.sin(a), p.$2 - length * math.cos(a));
  }

  const ankle = (170.0, 420.0);
  final knee = from(ankle, _leg, shin), hip = from(knee, _leg, thigh);
  final shoulder = from(hip, _torso, trunk);
  final elbow = from(shoulder, _arm / 2, arm);
  final wrist = from(elbow, _arm / 2, arm);
  final nose = from(shoulder, _head, trunk);
  (double, double) at(int i) => switch (i) {
    < 11 => nose,
    11 || 12 => shoulder,
    13 || 14 => elbow,
    >= 15 && <= 22 => wrist,
    23 || 24 => hip,
    25 || 26 => knee,
    27 || 28 => ankle,
    29 || 30 => (ankle.$1 - 10, ankle.$2 + 6),
    _ => (ankle.$1 + 26, ankle.$2 + 6),
  };
  return [
    for (var i = 0; i < landmarkCount; i++)
      Landmark(at(i).$1 / sceneWidth, at(i).$2 / sceneHeight, 0, 1),
  ];
}

/// One image of a scene and what the detector measured and decided on it.
class FallStep {
  const FallStep(this.frame, this.state, this.reading);

  final PoseFrame frame;
  final FallState state;
  final FallReading? reading;
}

/// Runs the real detector on a scene.
List<FallStep> playScene(FallScene scene, Thresholds thresholds) {
  final detector = FallDetector(thresholds);
  return [
    for (final f in scene.frames())
      FallStep(f, detector.process(f), detector.reading),
  ];
}
