// Lot 3, F10: next target from the history of the same exercise.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/progression.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  var day = 0;
  HistoryEntry entry(
    List<int> sets, {
    int? target = 8,
    double loss = 10,
    String exercise = 'squat',
  }) => HistoryEntry(
    date: DateTime(2026, 12, 1 + day++),
    exercise: exercise,
    view: 'profil',
    counted: sets.fold(0, (a, b) => a + b),
    attempts: sets.fold(0, (a, b) => a + b),
    seconds: 60,
    targetReps: target,
    setCounts: sets,
    maxLossPct: loss,
  );

  test('no history: no suggestion', () {
    expect(suggest(const [], 'squat', thresholds), isNull);
  });

  test('every set at target without fatigue: two more', () {
    final s = suggest(
      [
        entry([8, 8, 8]),
      ],
      'squat',
      thresholds,
    )!;
    expect(s.targetReps, 10);
    expect(s.reason, contains('8'));
  });

  test('a fatigue alert keeps the target', () {
    // vl_alert_pct is 30: a 35 % loss is an alert.
    expect(
      suggest(
        [
          entry([8, 8, 8], loss: 35),
        ],
        'squat',
        thresholds,
      )!.targetReps,
      8,
    );
  });

  test(
    'a missed set keeps the target; two missed sessions in a row lower it',
    () {
      expect(
        suggest(
          [
            entry([8, 8, 6]),
          ],
          'squat',
          thresholds,
        )!.targetReps,
        8,
      );
      expect(
        suggest(
          [
            entry([8, 8, 6]),
            entry([8, 7, 5]),
          ],
          'squat',
          thresholds,
        )!.targetReps,
        6,
      );
    },
  );

  test('a free session suggests its best set as the target', () {
    expect(
      suggest(
        [
          entry([11], target: null),
        ],
        'squat',
        thresholds,
      )!.targetReps,
      11,
    );
  });

  test(
    'only the same exercise counts, the newest session decides, bounds hold',
    () {
      final entries = [
        entry([8, 8, 8]),
        entry([20, 20], target: 20),
        entry([3], target: 5, exercise: 'dips'),
        entry([4, 4], target: 5, exercise: 'dips'),
      ];
      expect(suggest(entries, 'squat', thresholds)!.targetReps, 20); // max_reps
      expect(suggest(entries, 'dips', thresholds)!.targetReps, 5); // min_reps
      expect(suggest(entries, 'jump_squat', thresholds), isNull);
    },
  );
}
