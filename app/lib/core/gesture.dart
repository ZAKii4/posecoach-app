/// R2: touchless gesture control from the skeleton alone ([PoseFrame]).
/// Mirror of `lab/posecoach/gesture.py` (parity checked by `test/core/gesture_test.dart`).
library;

import 'dart:math' as math;

import 'features.dart';
import 'model.dart';
import 'thresholds.dart';

class GestureUpdate {
  const GestureUpdate(this.active, this.progress, this.triggered);

  final bool active;
  final double progress;
  final bool triggered;
}

Point? _pixel(PoseFrame frame, int index, double vmin) {
  final p = frame.landmarks[index];
  if (!(p.v >= vmin) || !p.x.isFinite || !p.y.isFinite) return null;
  return (x: p.x * frame.width, y: p.y * frame.height);
}

/// True when both wrists (15, 16) are visible and above the head by [headMargin] torso lengths.
bool isHandsUp(PoseFrame frame, double vmin, double headMargin) {
  final pts = <int, Point>{};
  for (final i in const [0, 7, 8, 11, 12, 15, 16, 23, 24]) {
    final p = _pixel(frame, i, vmin);
    if (p != null) pts[i] = p;
  }
  if (!pts.containsKey(15) || !pts.containsKey(16)) return false;
  final torso = torsoPoints((i) => pts[i]);
  if (torso == null) return false;
  final hip = torso.hip, shoulder = torso.shoulder;
  final torsoLen = math.sqrt(
    math.pow(shoulder.x - hip.x, 2) + math.pow(shoulder.y - hip.y, 2),
  );
  if (torsoLen <= 1e-6) return false;
  final double headY;
  if (pts.containsKey(0)) {
    headY = pts[0]!.y;
  } else if (pts.containsKey(7) || pts.containsKey(8)) {
    final ears = [?pts[7]?.y, ?pts[8]?.y];
    headY = ears.reduce((a, b) => a + b) / ears.length;
  } else {
    headY = shoulder.y;
  }
  final limitY = headY - headMargin * torsoLen;
  return pts[15]!.y < limitY && pts[16]!.y < limitY;
}

/// Stateful hold detector for the hands-up touchless gesture.
class HandsUpDetector {
  HandsUpDetector(Thresholds thresholds)
    : _vmin = thresholds.visibilityMin,
      _holdS = thresholds.value('gesture', 'hold_s'),
      _headMargin = thresholds.value('gesture', 'head_margin'),
      _gapS = thresholds.value('gesture', 'gap_s'),
      _cooldownS = thresholds.value('gesture', 'cooldown_s');

  final double _vmin, _holdS, _headMargin, _gapS, _cooldownS;
  double? _startT;
  double? _lastT;
  double _cooldownUntil = -1e18;

  void reset() {
    _startT = null;
    _lastT = null;
  }

  GestureUpdate update(PoseFrame? frame, int tUs) {
    final now = tUs / 1e6;
    if (_lastT != null && (now <= _lastT! || now - _lastT! > _gapS)) {
      _startT = null;
    }
    _lastT = now;
    if (now < _cooldownUntil || frame == null) {
      _startT = null;
      return const GestureUpdate(false, 0, false);
    }
    if (!isHandsUp(frame, _vmin, _headMargin)) {
      _startT = null;
      return const GestureUpdate(false, 0, false);
    }
    if (_startT == null) {
      _startT = now;
      return const GestureUpdate(true, 0, false);
    }
    final elapsed = now - _startT!;
    final progress = _holdS > 0 ? (elapsed / _holdS).clamp(0.0, 1.0) : 1.0;
    if (elapsed >= _holdS) {
      _startT = null;
      _cooldownUntil = now + _cooldownS;
      return const GestureUpdate(true, 1, true);
    }
    return GestureUpdate(true, progress, false);
  }
}
