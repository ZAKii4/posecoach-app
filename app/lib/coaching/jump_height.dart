/// V2: jump height from the flight time, h = g * T^2 / 8 (ballistics, no pixel scale).
///
/// Mirror of `lab/posecoach/jump_height.py`. Concept: docs/vision/V2-hauteur-saut.md.
library;

import 'dart:math' as math;

import '../core/thresholds.dart';
import 'rep_counter.dart';

/// m/s^2, a physical constant (not a tunable threshold).
const gravity = 9.80665;

class JumpResult {
  const JumpResult(this.flightS, this.heightM);

  /// Corrected flight time in seconds, and the estimated height in metres.
  final double flightS, heightM;
}

/// Height of the jump in this repetition, or null without a visible flight.
JumpResult? jumpHeight(RepEvent event, Thresholds thresholds) {
  if (event.features.isEmpty) return null;
  final scale = torsoPx(event.features.last); // one for the whole repetition
  final samples = <(int, double)>[
    for (final f in event.features)
      if (anklePx(f) case final a?) (f.t, a / scale),
  ];
  if (samples.length < 3) return null;
  final ordered = [for (final s in samples) s.$2]..sort();
  final percentile = thresholds.value('jump_height', 'ground_percentile');
  final ground = ordered[(percentile * (ordered.length - 1)).toInt()];
  final d =
      thresholds.value('jump_squat', 'flight_rise') *
      thresholds.value('jump_squat', 'ground_ratio');
  final rises = [for (final s in samples) (s.$1, ground - s.$2)];

  final runs = <(int, int)>[];
  int? first;
  for (var i = 0; i < rises.length; i++) {
    final rise = rises[i].$2;
    if (rise > d && first == null) first = i;
    if (first != null && (rise <= d || i == rises.length - 1)) {
      runs.add((first, rise > d ? i : i - 1));
      first = null;
    }
  }

  double crossing(int a, int b) {
    final (ta, ra) = rises[a];
    final (tb, rb) = rises[b];
    if (rb == ra) return ta.toDouble();
    return ta + (d - ra) / (rb - ra) * (tb - ta);
  }

  (double, double)? best;
  for (final (f, l) in runs) {
    final start = f > 0 ? crossing(f - 1, f) : rises[f].$1.toDouble();
    final end = l + 1 < rises.length
        ? crossing(l, l + 1)
        : rises[l].$1.toDouble();
    if (best == null || end - start > best.$2 - best.$1) best = (start, end);
  }
  if (best == null) return null;
  final measured = (best.$2 - best.$1) / 1e6;
  if (measured <= 0) return null;
  final dMetres = d * thresholds.value('jump_height', 'torso_m');
  final flight = math.sqrt(measured * measured + 8 * dMetres / gravity);
  return JumpResult(flight, gravity * measured * measured / 8 + dMetres);
}
