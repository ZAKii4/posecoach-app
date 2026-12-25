/// Lot 3, F9: mobility test (slow deep squats), read at the deepest image.
///
/// Mirror of `lab/posecoach/mobility.py`. No norm is applied.
/// Concept: docs/vision/F9-tests.md.
library;

import '../core/features.dart';
import 'rep_counter.dart';

class Mobility {
  const Mobility(this.knee, this.shin, this.trunk);

  /// Degrees: lowest knee angle; shin tilt and trunk angle from vertical at that image.
  final double knee;
  final double? shin, trunk;
}

/// Null when no knee angle is visible.
Mobility? deepest(List<Features> features) {
  Features? at;
  double? low;
  for (final f in features) {
    final knee = countingAngle(f, 'knee');
    if (knee != null && (low == null || knee < low)) {
      low = knee;
      at = f;
    }
  }
  if (at == null || low == null) return null;
  return Mobility(low, countingAngle(at, 'shin'), at.angles['trunk']);
}

/// Keeps the deepest of the repetitions it is given.
class MobilityMonitor {
  Mobility? best;
  int count = 0;

  Mobility? update(List<Features> features) {
    final m = deepest(features);
    if (m != null) {
      count++;
      if (best == null || m.knee < best!.knee) best = m;
    }
    return m;
  }
}
