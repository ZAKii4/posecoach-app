/// Lot 2, F5: paths of the shoulder centre and the hip centre during one repetition.
///
/// Mirror of `lab/posecoach/trajectory.py`. Points are relative to the ankle centre, in torso
/// lengths (y downwards). No good/bad threshold: none was tuned on data.
/// Concept: docs/vision/F5-trajectoire.md.
library;

import 'rep_counter.dart';

class RepPath {
  const RepPath(this.points, this.horizontal, this.vertical, this.ratio);

  final List<(double, double)> points;

  /// Torso lengths: max x - min x, and max y - min y.
  final double horizontal, vertical;

  /// horizontal / vertical (0: a perfectly vertical path); null without vertical travel.
  final double? ratio;
}

class RepPaths {
  const RepPaths(this.shoulder, this.hip);

  final RepPath? shoulder, hip;
}

RepPath? _path(RepEvent event, String name) {
  final points = <(double, double)>[];
  for (final f in event.features) {
    final m = f.measures;
    final x = m['${name}_x'], y = m['${name}_y'];
    final ax = m['ankle_x'], ay = m['ankle_y'];
    if (x == null || y == null || ax == null || ay == null) continue;
    points.add((x - ax, y - ay));
  }
  if (points.length < 2) return null;
  var minX = points.first.$1, maxX = minX, minY = points.first.$2, maxY = minY;
  for (final (x, y) in points) {
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
  final horizontal = maxX - minX, vertical = maxY - minY;
  return RepPath(
    points,
    horizontal,
    vertical,
    vertical > 0 ? horizontal / vertical : null,
  );
}

/// Paths of one repetition; a frame without the point or the ankles is skipped.
RepPaths repPaths(RepEvent event) =>
    RepPaths(_path(event, 'shoulder'), _path(event, 'hip'));
