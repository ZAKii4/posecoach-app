/// D1: skeleton guard (left/right swaps undone, aberrant points hidden). Python mirror:
/// `lab/posecoach/guard.py`; concept: `docs/concepts/16-garde-squelette.md`.
library;

import 'dart:math' as math;

import 'features.dart' show Point, distance, torsoPoints;
import 'model.dart';
import 'thresholds.dart';

/// Chains swapped together: (left indices, right indices).
const guardLimbs = <String, (List<int>, List<int>)>{
  'legs': ([23, 25, 27, 29, 31], [24, 26, 28, 30, 32]),
  'arms': ([11, 13, 15, 17, 19, 21], [12, 14, 16, 18, 20, 22]),
};

/// (proximal, distal) bones whose length is followed.
const guardBones = <(int, int)>[
  (23, 25),
  (25, 27),
  (24, 26),
  (26, 28),
  (11, 13),
  (13, 15),
  (12, 14),
  (14, 16), //
];

/// Points checked for spikes.
const guardJoints = <int>[25, 26, 27, 28, 13, 14, 15, 16];

class GuardReport {
  final List<String> swapped = [];
  final List<int> rejected = [];
}

class SkeletonGuard {
  SkeletonGuard(Thresholds thresholds)
    : _vmin = thresholds.visibilityMin,
      _swapRatio = thresholds.value('guard', 'swap_ratio'),
      _swapMin = thresholds.value('guard', 'swap_min'),
      _residualMax = thresholds.value('guard', 'residual_max'),
      _boneTolerance = thresholds.value('guard', 'bone_tolerance'),
      _boneWindow = thresholds.value('guard', 'bone_window').toInt(),
      _torsoDecay = thresholds.value('guard', 'torso_decay'),
      _gapS = thresholds.value('guard', 'gap_s');

  final double _vmin, _swapRatio, _swapMin, _residualMax, _boneTolerance;
  final double _torsoDecay, _gapS;
  final int _boneWindow;

  PoseFrame? _last;
  final Map<int, List<(int, Point)>> _seen = {};
  double _torso = 0;
  final Map<(int, int), List<double>> _bones = {
    for (final b in guardBones) b: [],
  };

  void reset() {
    _last = null;
    _seen.clear();
    _torso = 0;
    for (final h in _bones.values) {
      h.clear();
    }
  }

  Point? _px(PoseFrame frame, int i) {
    final p = frame.landmarks[i];
    if (!(p.v >= _vmin) || !p.x.isFinite || !p.y.isFinite) return null;
    return (x: p.x * frame.width, y: p.y * frame.height);
  }

  double? _chainCost(
    PoseFrame now,
    List<int> a,
    PoseFrame before,
    List<int> b,
  ) {
    var total = 0.0;
    var n = 0;
    for (var k = 0; k < a.length; k++) {
      final p = _px(now, a[k]), q = _px(before, b[k]);
      if (p != null && q != null) {
        total += distance(p, q);
        n++;
      }
    }
    return n == 0 ? null : total / n;
  }

  /// Distance, in torso lengths, between the point and its constant-velocity prediction.
  double? residual(PoseFrame frame, int point) {
    final seen = _seen[point];
    final p = _px(frame, point);
    if (p == null || seen == null || seen.length < 2 || _torso <= 0) {
      return null;
    }
    final (t0, p0) = seen[0];
    final (t1, p1) = seen[1];
    if ((frame.t - t1) / 1e6 > _gapS || t1 <= t0) return null;
    final k = (frame.t - t1) / (t1 - t0);
    final guess = (x: p1.x + k * (p1.x - p0.x), y: p1.y + k * (p1.y - p0.y));
    return distance(p, guess) / _torso;
  }

  static double _median(List<double> values) {
    final s = [...values]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  double _boneOff(PoseFrame frame, int point) {
    var worst = 0.0;
    for (final bone in guardBones) {
      if (bone.$1 != point && bone.$2 != point) continue;
      final history = _bones[bone]!;
      final p = _px(frame, bone.$1), q = _px(frame, bone.$2);
      if (p == null || q == null || history.length < _boneWindow ~/ 2) continue;
      final ref = _median(history);
      if (ref > 0) {
        worst = math.max(worst, (distance(p, q) / _torso - ref).abs() / ref);
      }
    }
    return worst;
  }

  bool _isSpike(PoseFrame frame, int point) {
    final r = residual(frame, point);
    return r != null &&
        r > _residualMax &&
        _boneOff(frame, point) > _boneTolerance;
  }

  (PoseFrame, GuardReport) update(PoseFrame frame) {
    final report = GuardReport();
    final points = [...frame.landmarks];
    final torso = torsoPoints((i) => _px(frame, i));
    if (torso != null) {
      _torso = math.max(
        _torso * _torsoDecay,
        distance(torso.hip, torso.shoulder),
      );
    }
    final last = _last;
    if (last != null && _torso > 0 && frame.t > last.t) {
      for (final MapEntry(key: name, value: (left, right))
          in guardLimbs.entries) {
        final straight = [
          _chainCost(frame, left, last, left),
          _chainCost(frame, right, last, right),
        ];
        final crossed = [
          _chainCost(frame, left, last, right),
          _chainCost(frame, right, last, left),
        ];
        if (straight.contains(null) || crossed.contains(null)) continue;
        final keep = (straight[0]! + straight[1]!) / _torso;
        final swap = (crossed[0]! + crossed[1]!) / _torso;
        if (swap * _swapRatio < keep && keep - swap > _swapMin) {
          for (var k = 0; k < left.length; k++) {
            final a = points[left[k]];
            points[left[k]] = points[right[k]];
            points[right[k]] = a;
          }
          report.swapped.add(name);
        }
      }
      frame = PoseFrame(
        frame.t,
        List.of(points),
        frame.width,
        frame.height,
        frame.quality,
      );
      for (final point in guardJoints) {
        if (_isSpike(frame, point)) {
          points[point] = const Landmark(0, 0, 0, 0);
          report.rejected.add(point);
          _seen.remove(point); // no prediction from a stale history
        }
      }
      if (report.rejected.isNotEmpty) {
        frame = PoseFrame(
          frame.t,
          List.of(points),
          frame.width,
          frame.height,
          frame.quality,
        );
      }
    }
    if (_torso > 0) {
      for (final bone in guardBones) {
        final p = _px(frame, bone.$1), q = _px(frame, bone.$2);
        if (p != null && q != null) {
          final h = _bones[bone]!..add(distance(p, q) / _torso);
          if (h.length > _boneWindow) h.removeAt(0);
        }
      }
    }
    for (final i in guardJoints) {
      final p = _px(frame, i);
      if (p != null) {
        final h = _seen.putIfAbsent(i, () => [])..add((frame.t, p));
        if (h.length > 2) h.removeAt(0);
      }
    }
    _last = frame;
    return (frame, report);
  }
}
