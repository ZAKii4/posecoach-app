/// Tempo and range of motion of one repetition (lot 1, F2).
///
/// Mirror of `lab/posecoach/tempo.py`. Concept: docs/vision/F2-tempo-amplitude.md.
library;

import '../core/thresholds.dart';
import 'rep_counter.dart';

const _tempoJoint = {'squat': 'knee', 'dips': 'elbow', 'jump_squat': 'knee'};

class RepTempo {
  const RepTempo(
    this.descentS,
    this.bottomS,
    this.ascentS,
    this.minAngle,
    this.rangeDeg,
  );

  /// Seconds of each phase: they add up to the time between the two tops.
  final double descentS, bottomS, ascentS;

  /// Degrees: lowest counting angle, and highest top minus that lowest angle.
  final double minAngle, rangeDeg;

  /// "1.6-0.4-0.8": descent, pause at the bottom, ascent, in seconds.
  String get notation =>
      [descentS, bottomS, ascentS].map((s) => s.toStringAsFixed(1)).join('-');
}

/// Null for an unknown exercise or fewer than two visible samples.
RepTempo? repTempo(RepEvent event, String exercise, Thresholds thresholds) {
  final joint = _tempoJoint[exercise];
  if (joint == null) return null;
  final samples = <(int, double)>[
    for (final f in event.features)
      if (countingAngle(f, joint) case final a?) (f.t, a),
  ];
  if (samples.length < 2) return null;
  final low = samples.map((s) => s.$2).reduce((a, b) => a < b ? a : b);
  final band = low + thresholds.value('tempo', 'bottom_band_deg');
  final first = samples.indexWhere((s) => s.$2 <= band);
  final last = samples.lastIndexWhere((s) => s.$2 <= band);
  int highest(int from, int to) {
    var best = from;
    for (var i = from + 1; i <= to; i++) {
      if (samples[i].$2 > samples[best].$2) best = i;
    }
    return best;
  }

  final before = highest(0, first), after = highest(last, samples.length - 1);
  double seconds(int a, int b) => (samples[b].$1 - samples[a].$1) / 1e6;
  final top = samples[before].$2 > samples[after].$2
      ? samples[before].$2
      : samples[after].$2;
  return RepTempo(
    seconds(before, first),
    seconds(first, last),
    seconds(last, after),
    low,
    top - low,
  );
}
