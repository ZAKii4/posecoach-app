/// Fatigue as velocity loss (F10): VL_n = 100 * (v_best - v_n) / v_best.
///
/// Mirror of `lab/posecoach/fatigue.py` (ascent cut by `tempo.bottom_band_deg`, D4). Concept: docs/concepts/09-fatigue.md.
library;

import '../core/thresholds.dart';
import 'rep_counter.dart';

const _fatigueJoint = {'squat': 'knee', 'dips': 'elbow'};

class FatigueUpdate {
  const FatigueUpdate(this.speed, this.bestSpeed, this.lossPct, this.alert);

  /// Degrees per second of this repetition, and the best of the series.
  final double speed, bestSpeed;

  /// 0 for the best repetition so far.
  final double lossPct;
  final bool alert;
}

/// Mean ascent speed in deg/s over the ascent proper: from the last image within
/// [bandDeg] of the lowest angle (the bottom pause is left out) to the first image within
/// [bandDeg] of the highest angle reached afterwards (D4); null without a usable rise.
double? ascentSpeed(RepEvent event, String exercise, double bandDeg) {
  final joint = _fatigueJoint[exercise];
  if (joint == null) return null;
  final samples = <(int, double)>[
    for (final f in event.features)
      if (countingAngle(f, joint) case final a?) (f.t, a),
  ];
  if (samples.length < 2) return null;
  var low = 0;
  for (var i = 1; i < samples.length; i++) {
    if (samples[i].$2 < samples[low].$2) low = i;
  }
  var top = low;
  for (var i = low + 1; i < samples.length; i++) {
    if (samples[i].$2 > samples[top].$2) top = i;
  }
  final lowAngle = samples[low].$2, topAngle = samples[top].$2;
  var start = low;
  for (var i = low; i <= top; i++) {
    if (samples[i].$2 <= lowAngle + bandDeg) start = i;
  }
  int? end;
  for (var j = start + 1; j <= top; j++) {
    if (samples[j].$2 >= topAngle - bandDeg) {
      end = j;
      break;
    }
  }
  if (end == null) return null;
  final dt = (samples[end].$1 - samples[start].$1) / 1e6;
  final rise = samples[end].$2 - samples[start].$2;
  if (dt <= 0 || rise <= 0) return null;
  return rise / dt;
}

/// Feeds on counted repetitions; the best speed seen so far is the reference.
class FatigueMonitor {
  FatigueMonitor(Thresholds thresholds)
    : alertPct = thresholds.value('fatigue', 'vl_alert_pct'),
      bandDeg = thresholds.value('tempo', 'bottom_band_deg');

  final double alertPct, bandDeg;
  double _best = 0;

  void reset() => _best = 0;

  /// Null for an uncounted attempt or when the speed cannot be measured.
  FatigueUpdate? update(RepEvent event, String exercise) {
    if (!event.counted) return null;
    final speed = ascentSpeed(event, exercise, bandDeg);
    if (speed == null) return null;
    if (speed > _best) _best = speed;
    final loss = 100 * (_best - speed) / _best;
    return FatigueUpdate(speed, _best, loss, loss >= alertPct);
  }
}
