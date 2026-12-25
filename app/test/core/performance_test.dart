import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/performance.dart';
import 'package:posecoach/core/thresholds.dart';

final _config = Thresholds.parse(
  '{"version":1,"visibility_min":0.5,"performance":'
  '{"min_form_fps":12,"min_count_fps":8,"window_s":2,"recover_ratio":1.2}}',
);

/// Feeds [seconds] of images at [fps] from [from] microseconds; returns the last level.
(Performance, int) _feed(
  PerformanceMonitor m,
  double fps,
  double seconds,
  int from,
) {
  final step = (1e6 / fps).round();
  var t = from;
  late Performance level;
  for (var i = 0; i < (fps * seconds).round(); i++) {
    level = m.update(t);
    t += step;
  }
  return (level, t);
}

void main() {
  test('no decision before a full window: the phone is not judged on its first images', () {
    final m = PerformanceMonitor(_config);
    expect(_feed(m, 5, 1, 0).$1, Performance.normal);
    expect(m.fps, isNull);
  });

  test(
    '25 images/s is normal, 10 cuts the posture advice, 6 warns about counting',
    () {
      final m = PerformanceMonitor(_config);
      var (level, t) = _feed(m, 25, 3, 0);
      expect(level, Performance.normal);
      expect(m.fps, closeTo(25, 1));
      (level, t) = _feed(m, 10, 3, t);
      expect(level, Performance.noForm);
      (level, t) = _feed(m, 6, 3, t);
      expect(level, Performance.tooSlow);
    },
  );

  test(
    'coming back needs 20 % above the threshold, so the mode does not flicker',
    () {
      final m = PerformanceMonitor(_config);
      var (level, t) = _feed(m, 10, 3, 0);
      expect(level, Performance.noForm);
      (level, t) = _feed(m, 13, 3, t); // above 12, below 14.4
      expect(level, Performance.noForm);
      (level, t) = _feed(m, 20, 3, t);
      expect(level, Performance.normal);
    },
  );

  test('a long pause without images is not read as a slow phone', () {
    final m = PerformanceMonitor(_config);
    final (_, t) = _feed(m, 25, 3, 0);
    expect(
      m.update(t + 10000000),
      Performance.normal,
    ); // 10 s gap (camera paused)
  });
}
