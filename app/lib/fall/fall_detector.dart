/// M10: two-phase fall detection. Python mirror: `lab/posecoach/fall.py`.
///
/// Hidden fall: the pose model often loses a person while they fall, so the fast descent is
/// never measured. If the skeleton disappears and comes back within `hidden_max_s` of the last
/// upright image, with the hips `hidden_drop` torsos lower and the body lying, it counts as an
/// impact.
library;

import 'dart:math' as math;

import '../core/features.dart';
import '../core/median.dart';
import '../core/model.dart';
import '../core/thresholds.dart';

enum FallState { normal, impact, confirming, alert, cancelled }

/// What was measured on the last image, for display only: decisions stay in [FallDetector].
class FallReading {
  const FallReading(this.speed, this.trunk, this.lying, this.stillS);

  /// Downward hip speed in torso lengths per second.
  final double speed;

  /// Trunk angle from the vertical in degrees.
  final double trunk;
  final bool lying;

  /// Seconds of stillness counted so far; null outside the confirmation.
  final double? stillS;
}

class FallDetector {
  FallDetector(this.thresholds);

  final Thresholds thresholds;
  FallState state = FallState.normal;
  final List<(int, double, double)> _hips = [];
  final List<(int, double)> _torsos = [];
  final List<(int, double, double)> _recentHips = [];
  Point? _anchor; // where the person lies still
  int _since = 0; // start of the impact, or of the current stillness
  int? _uprightSince, _lostSince;
  (int, double)? _lastUpright; // time and hip height
  int? _hiddenDropT; // end of a gap that may have hidden a fall

  /// Null when the last image had no usable torso.
  FallReading? reading;

  double _config(String key) => thresholds.value('fall', key);

  void reset() {
    state = FallState.normal;
    _hips.clear();
    _torsos.clear();
    _recentHips.clear();
    _anchor = null;
    _since = 0;
    _uprightSince = null;
    _lostSince = null;
    _lastUpright = null;
    _hiddenDropT = null;
    reading = null;
  }

  /// An image at time [t] in which no usable pose was found.
  FallState tick(int t) {
    reading = null;
    if (state == FallState.cancelled) state = FallState.normal;
    if (state == FallState.impact || state == FallState.confirming) {
      // Stillness already observed on the floor still counts.
      _lostSince ??= _since;
      final wait = _config('confirm_s') + _config('lost_skeleton_extra_s');
      if (t - _lostSince! >= wait * 1e6) state = FallState.alert;
    }
    return state;
  }

  FallState process(PoseFrame frame) {
    if (_hips.isNotEmpty && frame.t <= _hips.last.$1) return state;
    final pixel = pixelReader(frame, thresholds.visibilityMin);
    final torso = torsoPoints(pixel);
    if (torso == null) return tick(frame.t);
    _lostSince = null;
    final angle = trunkAngle(torso.hip, torso.shoulder);
    if (angle == null) return state;

    final previous = _hips.isEmpty ? frame.t : _hips.last.$1;
    final vy = _descentSpeed(
      frame.t,
      torso.hip,
      distance(torso.hip, torso.shoulder),
    );
    final lying = _lying(angle, [
      for (var i = 0; i < landmarkCount; i++) ?pixel(i),
    ]);
    final upright = angle <= 90 - _config('trunk_horizontal_max');
    _watchGap(frame.t, frame.t - previous, torso.hip.y, upright);
    _step(frame.t, vy, _smoothed(frame.t, torso.hip), lying, upright);
    reading = FallReading(
      vy,
      angle,
      lying,
      state == FallState.confirming ? (frame.t - _since) / 1e6 : null,
    );
    return state;
  }

  /// Downward hip speed over a short window, in torso lengths per second.
  double _descentSpeed(int t, Point hip, double length) {
    _torsos.add((t, length));
    while (t - _torsos.first.$1 > _config('torso_window_s') * 1e6) {
      _torsos.removeAt(0);
    }
    _hips.add((t, hip.x, hip.y));
    final window = _config('velocity_window_s') * 1e6;
    while (_hips.length > 2 && t - _hips[1].$1 >= window) {
      _hips.removeAt(0);
    }
    final (t0, _, y0) = _hips.first;
    // No reference, or a gap without pose.
    if (t == t0 || t - t0 > _config('gap_factor') * window) return 0;
    return (hip.y - y0) / ((t - t0) / 1e6) / _scale();
  }

  /// Remembers a gap after which the hips are much lower than on the last upright image.
  void _watchGap(int t, int gap, double hipY, bool upright) {
    final last = _lastUpright;
    if (gap >= _config('hidden_gap_s') * 1e6 && last != null) {
      final (t0, y0) = last;
      if (t - t0 <= _config('hidden_max_s') * 1e6 &&
          hipY - y0 >= _config('hidden_drop') * _scale()) {
        _hiddenDropT = t;
      }
    }
    if (upright) _lastUpright = (t, hipY);
  }

  /// Median hip position: keypoint jitter must not look like movement.
  Point _smoothed(int t, Point hip) {
    _recentHips.add((t, hip.x, hip.y));
    while (t - _recentHips.first.$1 > _config('still_window_s') * 1e6) {
      _recentHips.removeAt(0);
    }
    return (
      x: median(_recentHips.map((h) => h.$2)),
      y: median(_recentHips.map((h) => h.$3)),
    );
  }

  /// The recent maximum stays close to the standing torso length.
  double _scale() => _torsos.map((e) => e.$2).reduce(math.max);

  /// Trunk near horizontal and bounding box wider than tall.
  bool _lying(double angle, List<Point> points) {
    final xs = points.map((p) => p.x), ys = points.map((p) => p.y);
    final width = xs.reduce(math.max) - xs.reduce(math.min);
    final height = ys.reduce(math.max) - ys.reduce(math.min);
    final horizontal = angle > 90 - _config('trunk_horizontal_max');
    return horizontal && width > _config('bbox_aspect_min') * height;
  }

  void _step(int t, double vy, Point hip, bool lying, bool upright) {
    if (state == FallState.cancelled) state = FallState.normal;
    if ((state == FallState.normal || state == FallState.impact) &&
        vy >= _config('hip_vy_min')) {
      state = FallState.impact;
      _since = t;
    }
    final hidden = _hiddenDropT;
    if (state == FallState.normal && lying && hidden != null) {
      if (t - hidden <= _config('impact_window_s') * 1e6) {
        state = FallState.impact;
        _since = t;
      }
      _hiddenDropT = null;
    }
    if (state == FallState.impact) {
      if (lying) {
        state = FallState.confirming;
        _since = t;
        _uprightSince = null;
        _anchor = null;
      } else if (t - _since > _config('impact_window_s') * 1e6) {
        state = FallState.normal;
      }
    } else if (state == FallState.confirming || state == FallState.alert) {
      if (upright) {
        // One noisy image must not cancel: the person has to stay upright.
        _uprightSince ??= t;
        if (t - _uprightSince! >= _config('recover_s') * 1e6) {
          state = FallState.cancelled;
        }
        return;
      }
      _uprightSince = null;
      final anchor = _anchor;
      if (anchor == null) {
        _anchor = hip;
      } else if (distance(hip, anchor) > _config('still_radius') * _scale()) {
        _anchor = hip;
        _since = t;
      }
      if (t - _since >= _config('confirm_s') * 1e6) {
        state = FallState.alert;
      }
    }
  }
}
