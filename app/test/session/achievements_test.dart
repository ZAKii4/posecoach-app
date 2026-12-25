// Personal records and trophies: only measured sessions, nothing announced without a bar.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/achievements.dart';
import 'package:posecoach/session/history.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

HistoryEntry e(
  int day, {
  String exercise = 'squat',
  int counted = 8,
  int? attempts,
  double? score,
  double? range,
  double? jump,
  double? regularity,
  double loss = 0,
  String? error,
}) => HistoryEntry(
  date: DateTime(2026, 12, day),
  exercise: exercise,
  view: 'profil',
  counted: counted,
  attempts: attempts ?? counted,
  seconds: 60,
  meanScore: score,
  meanRangeDeg: range,
  bestJumpM: jump,
  meanRegularity: regularity,
  maxLossPct: loss,
  mainError: error,
);

void main() {
  test('the first session of an exercise is not announced as a record', () {
    expect(newRecords(const [], e(1, score: 80)), isEmpty);
    expect(
      newRecords([e(1, exercise: 'dips', score: 50)], e(2, score: 80)),
      isEmpty,
    );
  });

  test('records beaten: score, volume, range, jump, regularity', () {
    final earlier = [
      e(1, counted: 8, score: 70, range: 100, regularity: 80),
      e(2, counted: 10, score: 75, range: 105),
    ];
    final now = e(3, counted: 12, score: 82, range: 104, regularity: 85);
    final found = {for (final r in newRecords(earlier, now)) r.kind.id: r};
    expect(found.keys, unorderedEquals(['score', 'volume', 'regularity']));
    expect(found['score']!.previous, 75);
    expect(
      found['volume']!.text,
      'Plus grand volume : 12 rép. (avant 10 rép.)',
    );
    expect(newRecords(earlier, e(3, counted: 10, score: 75)), isEmpty); // ties
    final jumps = newRecords([
      e(1, exercise: 'jump_squat', jump: 0.24),
    ], e(2, exercise: 'jump_squat', jump: 0.27));
    expect(jumps.single.text, 'Meilleur saut : 27 cm (avant 24 cm)');
  });

  test('the delta compares with the latest scored session of the exercise', () {
    final earlier = [
      e(1, score: 60),
      e(3, score: 70),
      e(4), // unscored
      e(5, exercise: 'dips', score: 99),
    ];
    expect(previousScored(earlier, 'squat')?.meanScore, 70);
    expect(previousScored(earlier, 'jump_squat'), isNull);
  });

  test('no session: every trophy locked', () {
    final all = trophies(const [], thresholds);
    expect(all.length, 8);
    expect(all.where((t) => t.unlocked), isEmpty);
  });

  test('trophies unlock on the first session that earns them', () {
    final history = [
      e(1, counted: 6, attempts: 7, score: 70), // a miss: not flawless
      e(2, counted: 5, score: 91, regularity: 92, loss: 10),
      e(3, exercise: 'jump_squat', counted: 40, jump: 0.31, error: 'depth'),
      e(4, counted: 50),
    ];
    final got = {for (final t in trophies(history, thresholds)) t.id: t};
    expect(got['first']!.unlockedAt, DateTime(2026, 12, 1));
    expect(got['flawless']!.unlockedAt, DateTime(2026, 12, 2));
    expect(got['elite']!.unlockedAt, DateTime(2026, 12, 2));
    expect(got['metronome']!.unlockedAt, DateTime(2026, 12, 2));
    expect(got['tempo']!.unlockedAt, DateTime(2026, 12, 2));
    expect(got['jump']!.unlockedAt, DateTime(2026, 12, 3));
    expect(got['regular']!.unlockedAt, DateTime(2026, 12, 3));
    expect(got['hundred']!.unlockedAt, DateTime(2026, 12, 4)); // 6+5+40+50
  });

  test('tempo control needs a measured velocity loss', () {
    final got = {
      for (final t in trophies([e(1, counted: 9)], thresholds)) t.id: t,
    };
    expect(got['tempo']!.unlocked, isFalse); // loss 0: never measured
  });
}
