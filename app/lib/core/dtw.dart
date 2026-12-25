/// M7: Dynamic Time Warping with a Sakoe-Chiba band, and a score out of 100.
///
/// Mirror of `lab/posecoach/dtw.py` for scalar sequences.
library;

import 'dart:math' as math;

/// Mean cost per aligned pair (total cost along the best path / path length).
double dtwNormalized(List<double> a, List<double> b, int band) {
  if (a.isEmpty || b.isEmpty) throw ArgumentError('empty sequence');
  if (![...a, ...b].every((v) => v.isFinite)) {
    throw ArgumentError('sequences must contain only finite values');
  }
  final n = a.length, m = b.length;
  band = math.max(band, (n - m).abs());
  final cost = List.generate(
    n + 1,
    (_) => List<double>.filled(m + 1, double.infinity),
  );
  cost[0][0] = 0;
  for (var i = 1; i <= n; i++) {
    for (var j = math.max(1, i - band); j <= math.min(m, i + band); j++) {
      final local = (a[i - 1] - b[j - 1]).abs();
      cost[i][j] =
          local +
          math.min(
            cost[i - 1][j - 1],
            math.min(cost[i - 1][j], cost[i][j - 1]),
          );
    }
  }
  var i = n, j = m, length = 1;
  while (i != 1 || j != 1) {
    // On ties the diagonal comes first.
    var best = (i - 1, j - 1);
    for (final cell in [(i - 1, j), (i, j - 1)]) {
      if (cost[cell.$1][cell.$2] < cost[best.$1][best.$2]) best = cell;
    }
    i = best.$1;
    j = best.$2;
    length++;
  }
  return cost[n][m] / length;
}

/// Maps a normalized DTW distance to (0, 100]: 100 * exp(-distance / scale).
double dtwScore(double distance, double scale) =>
    100 * math.exp(-distance / scale);
