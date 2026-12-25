/// E4: one repetition analysed image by image, and compared with a reference repetition.
///
/// Mirror of `lab/posecoach/rep_analysis.py`. Concept: docs/vision/E4-analyse-repetition.md.
library;

import 'dart:math' as math;

import '../core/features.dart';
import '../core/model.dart';
import '../core/savgol.dart';
import '../core/thresholds.dart';
import 'rep_counter.dart';

typedef PathPoint = (double, double);

const _joint = {'squat': 'knee', 'dips': 'elbow', 'jump_squat': 'knee'};

class RepProfile {
  const RepProfile({
    required this.times,
    required this.angles,
    required this.speeds,
    required this.path,
    required this.bottom,
    required this.fastestDown,
    required this.fastestUp,
  });

  /// Seconds from the first image.
  final List<double> times;

  /// Counting angle (deg) and its slope (deg/s, negative while bending).
  final List<double?> angles, speeds;

  /// Shoulder centre from the support (ankles; wrists for dips), in torso lengths: x to the
  /// right, y downwards.
  final List<PathPoint?> path;

  /// Images of the lowest angle and of the two peak speeds.
  final int? bottom, fastestDown, fastestUp;
}

/// Index of the first best value; null if every value is null.
int? _best(List<double?> values, bool Function(double a, double b) better) {
  int? best;
  for (var i = 0; i < values.length; i++) {
    final v = values[i];
    if (v != null && (best == null || better(v, values[best]!))) best = i;
  }
  return best;
}

RepProfile analyse(
  List<PoseFrame> frames,
  String exercise,
  Thresholds thresholds,
) {
  final vmin = thresholds.visibilityMin;
  final extractor = FeatureExtractor(vmin);
  final support = exercise == 'dips' ? const [15, 16] : const [27, 28];
  final times = <double>[], angles = <double?>[], path = <PathPoint?>[];
  for (final f in frames) {
    final features = extractor.process(f);
    times.add((f.t - frames.first.t) / 1e6);
    angles.add(countingAngle(features, _joint[exercise]!));
    var n = 0;
    var bx = 0.0, by = 0.0;
    for (final i in support) {
      final p = f.landmarks[i];
      if (!(p.v >= vmin)) continue;
      n++;
      bx += p.x;
      by += p.y;
    }
    final x = features.measures['shoulder_x'],
        y = features.measures['shoulder_y'];
    final unit = extractor.torsoLength;
    path.add(
      n == 0 || x == null || y == null
          ? null
          : (x - bx / n * f.width / unit, y - by / n * f.height / unit),
    );
  }
  final speeds = savgol(
    times,
    angles,
    thresholds.value('review', 'speed_window').round(),
  ).slope;
  return RepProfile(
    times: times,
    angles: angles,
    speeds: speeds,
    path: path,
    bottom: _best(angles, (a, b) => a < b),
    fastestDown: _best(speeds, (a, b) => a < b),
    fastestUp: _best(speeds, (a, b) => a > b),
  );
}

/// Reference image at the same share of the descent, or of the ascent after the bottom.
List<int?> align(RepProfile rep, RepProfile reference) {
  final bottom = rep.bottom, refBottom = reference.bottom;
  if (bottom == null || refBottom == null) {
    return List.filled(rep.times.length, null);
  }
  final low = rep.times[bottom], refLow = reference.times[refBottom];
  final end = rep.times.last, refEnd = reference.times.last;
  return [
    for (final t in rep.times)
      _nearest(
        reference.times,
        t <= low
            ? refLow * (low > 0 ? t / low : 1)
            : refLow + (refEnd - refLow) * (t - low) / (end - low),
      ),
  ];
}

int _nearest(List<double> times, double wanted) {
  var best = 0;
  for (var i = 1; i < times.length; i++) {
    if ((times[i] - wanted).abs() < (times[best] - wanted).abs()) best = i;
  }
  return best;
}

/// Shift (dx, dy) of the shoulders on each image, and the image of the widest shift.
({List<PathPoint?> shifts, int? widest}) compare(
  RepProfile rep,
  RepProfile reference,
  List<int?> pairs,
) {
  final shifts = <PathPoint?>[
    for (var i = 0; i < pairs.length; i++)
      switch ((
        rep.path[i],
        pairs[i] == null ? null : reference.path[pairs[i]!],
      )) {
        ((final ax, final ay), (final bx, final by)) => (ax - bx, ay - by),
        _ => null,
      },
  ];
  return (
    shifts: shifts,
    widest: _best([
      for (final s in shifts) s == null ? null : shiftLength(s),
    ], (a, b) => a > b),
  );
}

double shiftLength(PathPoint s) => math.sqrt(s.$1 * s.$1 + s.$2 * s.$2);
