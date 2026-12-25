// B3 Revue Pro: angle on the replayed image, on the ghost, and their gap.
import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/ui/review_gap.dart';

PoseFrame frame(Map<int, (double, double)> points) => PoseFrame(
  0,
  [
    for (var i = 0; i < 33; i++)
      points.containsKey(i)
          ? Landmark(points[i]!.$1, points[i]!.$2, 0, 0.9)
          : const Landmark(0, 0, 0, 0),
  ],
  100,
  100,
);

void main() {
  test('live knee at 90 degrees, ghost straight: gap -90', () {
    final f = frame({23: (0.5, 0.3), 25: (0.5, 0.5), 27: (0.7, 0.5)});
    expect(liveAngle(f, 'squat', 0.5), closeTo(90, 1e-9));
    final ghost = List<(double, double)?>.filled(33, null);
    ghost[23] = (0.5, 0.3);
    ghost[25] = (0.5, 0.5);
    ghost[27] = (0.5, 0.7);
    expect(ghostAngle(ghost, f, 'squat'), closeTo(180, 1e-9));
    expect(angleGap(f, ghost, 'squat', 0.5), closeTo(-90, 1e-9));
  });

  test('nothing to compare: null, never a made-up angle', () {
    final f = frame({23: (0.5, 0.3), 25: (0.5, 0.5)});
    expect(liveAngle(f, 'squat', 0.5), isNull);
    expect(angleGap(f, null, 'squat', 0.5), isNull);
  });
}
