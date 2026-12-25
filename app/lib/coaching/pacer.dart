/// R3: real-time visual tempo pacer (e.g. 2-0.8-1.2-0.6 s cycle) drawn on the depth gauge.
/// Parameters come from `pacer` in config/thresholds.json.
library;

import 'dart:math' as math;

import '../core/thresholds.dart';

class PacerState {
  const PacerState(this.targetDepth, this.phaseLabel);

  /// Target depth between 0 (standing) and 1 (full target depth).
  final double targetDepth;

  /// Short French cue for the current phase.
  final String phaseLabel;
}

class TempoPacer {
  TempoPacer(Thresholds thresholds)
    : descentS = thresholds.value('pacer', 'descent_s'),
      holdS = thresholds.value('pacer', 'hold_s'),
      ascentS = thresholds.value('pacer', 'ascent_s'),
      topS = thresholds.value('pacer', 'top_s');

  final double descentS, holdS, ascentS, topS;

  double get cycleS => descentS + holdS + ascentS + topS;

  /// Smooth cosine ease 0 -> 1 over [u] in [0, 1].
  static double _ease(double u) =>
      0.5 * (1 - math.cos(math.pi * u.clamp(0.0, 1.0)));

  /// Target depth and label at [elapsedS] seconds since the pacer started.
  PacerState at(double elapsedS) {
    final period = cycleS;
    if (period <= 0) return const PacerState(0, 'Prêt');
    final t = ((elapsedS % period) + period) % period;
    if (t < descentS) {
      return PacerState(_ease(t / descentS), 'Descends');
    }
    final tHold = t - descentS;
    if (tHold < holdS) {
      return const PacerState(1.0, 'Tiens');
    }
    final tAscent = tHold - holdS;
    if (tAscent < ascentS) {
      return PacerState(1.0 - _ease(tAscent / ascentS), 'Remonte');
    }
    return const PacerState(0.0, 'Prêt');
  }
}
