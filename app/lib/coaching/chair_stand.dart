/// Lot 3, F9: the 30-second chair stand test (CDC STEADI protocol).
///
/// Mirror of `lab/posecoach/chair_stand.py` (full description there).
/// Concept: docs/vision/F9-tests.md.
library;

import '../core/features.dart';
import '../core/median.dart';
import '../core/thresholds.dart';
import 'rep_counter.dart';

class ChairStandResult {
  const ChairStandResult(
    this.stands,
    this.armsUsed,
    this.finished,
    this.elapsedS,
  );

  final int stands;

  /// The protocol scores 0 when the arms are used; the count is kept, flagged.
  final bool armsUsed;
  final bool finished;
  final double elapsedS;
}

/// CDC STEADI: below-average scores ("fewer than") by age band, men and women.
const chairStandBelowAverage = <(String, int, int)>[
  ('60-64', 14, 12),
  ('65-69', 12, 11),
  ('70-74', 12, 10),
  ('75-79', 11, 10),
  ('80-84', 10, 9),
  ('85-89', 8, 8),
  ('90-94', 7, 4),
];

class ChairStandTest {
  ChairStandTest(Thresholds t)
    : standingMin = t.value('chair_stand', 'standing_min'),
      seatedMax = t.value('chair_stand', 'seated_max'),
      durationUs = (t.value('chair_stand', 'duration_s') * 1e6).round(),
      armsMax = t.value('chair_stand', 'arms_max'),
      window = t.value('reps', 'median_window').toInt();

  final double standingMin, seatedMax, armsMax;
  final int durationUs, window;

  int? _start;
  final _angles = <double>[], _wrists = <double>[];
  String? _state;
  double? _last;
  bool _rising = false, _arms = false, _finished = false;
  int _stands = 0, _elapsed = 0;

  void update(Features features) {
    if (_finished) return;
    _start ??= features.t;
    final elapsed = features.t - _start!;
    if (elapsed > durationUs) {
      finish();
      return;
    }
    _elapsed = elapsed;
    final wrist = features.measures['wrist_shoulder'];
    if (wrist != null) {
      _wrists.add(wrist);
      if (_wrists.length > window) _wrists.removeAt(0);
      if (_wrists.length == window && median(_wrists) > armsMax) _arms = true;
    }
    final angle = countingAngle(features, 'knee');
    if (angle == null) return;
    _angles.add(angle);
    if (_angles.length > window) _angles.removeAt(0);
    if (_angles.length < window) return;
    final theta = median(_angles);
    _rising = _last != null && theta > _last!;
    if (theta >= standingMin) {
      if (_state == 'seated') _stands++;
      _state = 'standing';
    } else if (theta <= seatedMax) {
      _state = 'seated';
    }
    _last = theta;
  }

  /// Time is up: a rise past halfway counts (once).
  void finish() {
    if (_finished) return;
    _finished = true;
    final last = _last;
    if (_state == 'seated' &&
        _rising &&
        last != null &&
        last >= (seatedMax + standingMin) / 2) {
      _stands++;
    }
  }

  ChairStandResult result() =>
      ChairStandResult(_stands, _arms, _finished, _elapsed / 1e6);
}
