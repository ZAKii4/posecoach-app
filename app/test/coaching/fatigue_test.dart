import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/fatigue.dart';
import 'package:posecoach/coaching/rep_counter.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/thresholds.dart';

const _s = 1000000;

final _config = Thresholds.parse(
  '{"version":1,"visibility_min":0.5,"fatigue":{"vl_alert_pct":30},'
  '"tempo":{"bottom_band_deg":5}}',
);

/// 1 s down to 100 degrees, then [riseS] s up to 170, one sample every 0.1 s.
RepEvent _event(double riseS, {bool counted = true, String joint = 'knee'}) {
  const bottom = 100.0, top = 170.0;
  final feats = <Features>[];
  var t = 0;
  void add(double a) {
    feats.add(
      Features(t, {'${joint}_l': a, '${joint}_r': a}, const {}, const {}),
    );
    t += _s ~/ 10;
  }

  for (var k = 0; k < 10; k++) {
    add(top - (top - bottom) * k / 9);
  }
  final n = (riseS * 10).round();
  for (var k = 1; k <= n; k++) {
    add(bottom + (top - bottom) * k / n);
  }
  return RepEvent(1, 0, t, counted, const [], feats);
}

void main() {
  test('ascent speed: 70 degrees in 0.7 s is 100 deg/s', () {
    expect(ascentSpeed(_event(0.7), 'squat', 5), closeTo(100, 1e-9));
    expect(ascentSpeed(_event(1.0), 'squat', 5), closeTo(70, 1e-9));
  });

  test('velocity loss worked example triggers the alert at 30 %', () {
    final monitor = FatigueMonitor(_config);
    final first = monitor.update(_event(0.7), 'squat')!;
    expect(first.lossPct, closeTo(0, 1e-9));
    expect(first.alert, isFalse);
    final last = monitor.update(_event(1.0), 'squat')!;
    expect(last.lossPct, closeTo(30, 1e-9));
    expect(last.alert, isTrue);
  });

  test('uncounted attempt and wrong joint give null; reset forgets', () {
    final monitor = FatigueMonitor(_config);
    expect(monitor.update(_event(0.7, counted: false), 'squat'), isNull);
    expect(ascentSpeed(_event(0.7, joint: 'elbow'), 'squat', 5), isNull);
    expect(
      ascentSpeed(_event(0.7, joint: 'elbow'), 'dips', 5),
      closeTo(100, 1e-9),
    );
    monitor.update(_event(0.7), 'squat');
    monitor.reset();
    expect(monitor.update(_event(1.0), 'squat')!.lossPct, closeTo(0, 1e-9));
  });

  test('D4: a still pause at the bottom does not change the ascent speed', () {
    RepEvent paused(double pauseS) {
      final feats = <Features>[];
      var t = 0;
      void add(double a) {
        feats.add(Features(t, {'knee_l': a, 'knee_r': a}, const {}, const {}));
        t += _s ~/ 10;
      }

      for (var k = 0; k < 10; k++) {
        add(170 - 70 * k / 9);
      }
      for (var k = 0; k < (pauseS * 10).round(); k++) {
        add(100 + (k.isOdd ? 1.0 : -0.5));
      }
      add(100);
      for (var k = 1; k <= 7; k++) {
        add(100 + 70 * k / 7);
      }
      return RepEvent(1, 0, t, true, const [], feats);
    }

    for (final p in [0.0, 0.3, 0.6]) {
      expect(ascentSpeed(paused(p), 'squat', 5), closeTo(100, 1e-9));
    }
  });
}
