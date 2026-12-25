import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/chair_stand.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  test('same stands, arms flag and duration as Python on noisy series', () {
    final cases = fixture['chair_stand'] as List;
    expect(cases, hasLength(4));
    for (final (i, c as Map) in cases.indexed) {
      final test = ChairStandTest(thresholds);
      for (final row in c['rows'] as List) {
        final knee = (row[1] as num?)?.toDouble();
        test.update(
          Features(
            row[0] as int,
            knee == null ? const {} : {'knee_l': knee, 'knee_r': knee},
            const {},
            {'wrist_shoulder': (row[2] as num).toDouble()},
          ),
        );
      }
      test.finish();
      final r = test.result();
      expect(r.stands, c['stands'], reason: 'case $i');
      expect(r.armsUsed, c['arms_used'], reason: 'case $i');
      expect(
        r.elapsedS,
        closeTo(c['elapsed_s'] as num, 1e-9),
        reason: 'case $i',
      );
    }
  });

  test('the CDC table is complete and decreasing with age', () {
    expect(chairStandBelowAverage.first, ('60-64', 14, 12));
    for (var i = 1; i < chairStandBelowAverage.length; i++) {
      expect(
        chairStandBelowAverage[i].$2,
        lessThanOrEqualTo(chairStandBelowAverage[i - 1].$2),
      );
      expect(
        chairStandBelowAverage[i].$3,
        lessThanOrEqualTo(chairStandBelowAverage[i - 1].$3),
      );
    }
  });
}
