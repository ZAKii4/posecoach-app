// D1: the Dart skeleton guard swaps, rejects and outputs exactly like Python.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/guard.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/guard.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  for (final (i, c as Map) in (fixture['cases'] as List).indexed) {
    test('guard parity, case $i', () {
      final guard = SkeletonGuard(thresholds);
      final steps = c['steps'] as List;
      for (final (k, row as List) in (c['frames'] as List).indexed) {
        final frame = PoseFrame(
          row[0] as int,
          [
            for (final p in row[1] as List)
              Landmark(
                (p[0] as num).toDouble(),
                (p[1] as num).toDouble(),
                0,
                (p[2] as num).toDouble(),
              ),
          ],
          c['width'] as int,
          c['height'] as int,
        );
        final (out, report) = guard.update(frame);
        final want = steps[k] as Map;
        expect(report.swapped, want['swapped'], reason: 'image $k');
        expect(report.rejected, want['rejected'], reason: 'image $k');
        final points = want['points'] as List;
        for (var j = 0; j < landmarkCount; j++) {
          final p = points[j] as List;
          expect(out.landmarks[j].x, closeTo((p[0] as num).toDouble(), 1e-8));
          expect(out.landmarks[j].y, closeTo((p[1] as num).toDouble(), 1e-8));
          expect(out.landmarks[j].v, (p[2] as num).toDouble());
        }
      }
    });
  }

  test('reset forgets the previous image', () {
    final guard = SkeletonGuard(thresholds);
    final c = (fixture['cases'] as List).first as Map;
    PoseFrame frameAt(int k) {
      final row = (c['frames'] as List)[k] as List;
      return PoseFrame(
        row[0] as int,
        [
          for (final p in row[1] as List)
            Landmark(
              (p[0] as num).toDouble(),
              (p[1] as num).toDouble(),
              0,
              (p[2] as num).toDouble(),
            ),
        ],
        c['width'] as int,
        c['height'] as int,
      );
    }

    guard.update(frameAt(0));
    guard.reset();
    final (_, report) = guard.update(frameAt(1));
    expect(report.swapped, isEmpty);
    expect(report.rejected, isEmpty);
  });
}
