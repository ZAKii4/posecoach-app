import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/rep_counter.dart';
import 'package:posecoach/coaching/tempo.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/thresholds.dart';

final _config = Thresholds.parse(
  '{"version":1,"visibility_min":0.5,"tempo":{"bottom_band_deg":5}}',
);

/// One sample every 0.1 s; null means the joint was not visible.
RepEvent _event(List<double?> angles, {String joint = 'knee'}) {
  final feats = [
    for (var i = 0; i < angles.length; i++)
      Features(
        i * 100000,
        angles[i] == null
            ? const {}
            : {'${joint}_l': angles[i], '${joint}_r': angles[i]},
        const {},
        const {},
      ),
  ];
  return RepEvent(1, 0, feats.last.t, true, const [], feats);
}

void main() {
  test(
    'worked example: 1.6 s down, 0.3 s at the bottom, 0.8 s up, 90 degrees',
    () {
      final angles = <double?>[
        for (var i = 0; i < 16; i++) 170 - 90 * i / 16,
        80,
        82,
        84,
        83,
        for (var i = 1; i <= 8; i++) 80 + 90 * i / 8,
      ];
      final t = repTempo(_event(angles), 'squat', _config)!;
      expect(t.descentS, closeTo(1.6, 1e-9));
      expect(t.bottomS, closeTo(0.3, 1e-9));
      expect(t.ascentS, closeTo(0.8, 1e-9));
      expect(t.minAngle, 80);
      expect(t.rangeDeg, closeTo(90, 1e-9));
      expect(t.notation, '1.6-0.3-0.8');
    },
  );

  test('invisible frames are skipped, never invented', () {
    final t = repTempo(
      _event([170, null, 130, 90, null, 130, 170]),
      'squat',
      _config,
    )!;
    expect(t.descentS, closeTo(0.3, 1e-9));
    expect(t.rangeDeg, 80);
  });

  test('dips use the elbow; too few samples or unknown exercise give null', () {
    expect(
      repTempo(
        _event([170, 90, 170], joint: 'elbow'),
        'dips',
        _config,
      )!.rangeDeg,
      80,
    );
    expect(repTempo(_event([170, 90, 170]), 'dips', _config), isNull);
    expect(repTempo(_event([170]), 'squat', _config), isNull);
    expect(repTempo(_event([170, 90, 170]), 'lunge', _config), isNull);
  });
}
