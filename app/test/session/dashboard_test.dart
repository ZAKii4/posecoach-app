// Home dashboard and presets: only real sessions, never an invented figure.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/dashboard.dart';
import 'package:posecoach/session/history.dart';

HistoryEntry entry(
  DateTime date, {
  String exercise = 'squat',
  int counted = 8,
  double? score,
}) => HistoryEntry(
  date: date,
  exercise: exercise,
  view: 'profil',
  counted: counted,
  attempts: counted,
  seconds: 60,
  meanScore: score,
);

void main() {
  final now = DateTime(2026, 12, 24, 18);

  test('no session: an empty dashboard, no score, no record', () {
    final d = Dashboard.of(const [], now);
    expect(d.empty, isTrue);
    expect(d.streakDays, 0);
    expect(d.reps7d, 0);
    expect(d.meanScore7d, isNull);
    expect(d.lastRecord, isNull);
  });

  test('streak counts consecutive active days up to today or yesterday', () {
    final days = [
      entry(DateTime(2026, 12, 21, 9)),
      entry(DateTime(2026, 12, 22, 9)),
      entry(DateTime(2026, 12, 23, 9)),
      entry(DateTime(2026, 12, 23, 19)), // two sessions on one day: one day
    ];
    expect(Dashboard.of(days, now).streakDays, 3); // today not trained yet
    expect(
      Dashboard.of([...days, entry(DateTime(2026, 12, 24, 8))], now).streakDays,
      4,
    );
    expect(Dashboard.of([entry(DateTime(2026, 12, 20))], now).streakDays, 0);
  });

  test('best streak: the longest run of active days in the whole history', () {
    final d = Dashboard.of([
      for (final day in [1, 2, 3, 4, 5]) entry(DateTime(2026, 11, day, 9)),
      entry(DateTime(2026, 11, 30, 23)), // month boundary: 30/11 → 1/12
      entry(DateTime(2026, 12, 1, 7)),
      entry(DateTime(2026, 12, 23, 9)),
      entry(DateTime(2026, 12, 24, 9)),
    ], now);
    expect(d.bestStreakDays, 5);
    expect(d.streakDays, 2);
    expect(Dashboard.of(const [], now).bestStreakDays, 0);
  });

  test('streak across the spring daylight-saving change (23 h day)', () {
    // In zones with DST (e.g. TZ=Europe/Paris), 29 March 2026 lasts 23 h: a 24 h step
    // back from 30 March lands on 28 March 23:00 and used to break the streak.
    final d = Dashboard.of([
      entry(DateTime(2026, 3, 28, 9)),
      entry(DateTime(2026, 3, 29, 9)),
    ], DateTime(2026, 3, 30, 0, 30));
    expect(d.streakDays, 2);
  });

  test('7-day volume and mean score ignore older and unscored sessions', () {
    final d = Dashboard.of([
      entry(DateTime(2026, 12, 10), counted: 50, score: 10),
      entry(DateTime(2026, 12, 18), counted: 10, score: 80),
      entry(DateTime(2026, 12, 24, 9), counted: 6, score: 90),
      entry(
        DateTime(2026, 12, 23),
        counted: 4,
      ), // saved before the score existed
    ], now);
    expect(d.reps7d, 20);
    expect(d.meanScore7d, closeTo(85, 1e-12));
  });

  test('the last record is the newest session beating its exercise best', () {
    final d = Dashboard.of([
      entry(DateTime(2026, 12, 1), counted: 8),
      entry(DateTime(2026, 12, 2), counted: 10),
      entry(DateTime(2026, 12, 3), exercise: 'dips', counted: 30), // first dips
      entry(DateTime(2026, 12, 4), counted: 9),
    ], now);
    expect(d.lastRecord?.exercise, 'squat');
    expect(d.lastRecord?.reps, 10);
    expect(d.lastRecord?.date, DateTime(2026, 12, 2));
  });

  test('history keeps the session score across a save', () {
    final e = entry(DateTime(2026, 12, 24), score: 87.5);
    expect(HistoryEntry.fromJson(e.toJson()).meanScore, 87.5);
    final old = e.toJson()..remove('mean_score');
    expect(HistoryEntry.fromJson(old).meanScore, isNull);
  });

  test('the four presets come from the config', () {
    final t = Thresholds.parse(
      File('assets/thresholds.json').readAsStringSync(),
    );
    final presets = Preset.all(t.data);
    expect(presets.map((p) => p.name), [
      'Libre',
      'Force 5×5',
      'Hypertrophie 3×10',
      'Strict Technique',
    ]);
    expect(presets[0].plan.targetReps, isNull);
    expect(presets[1].plan.sets, 5);
    expect(presets[2].plan.targetReps, 10);
    expect(presets[3].plan.strict, isTrue);
  });

  group('activity calendar', () {
    HistoryEntry at(DateTime d, int n) => HistoryEntry(
      date: d,
      exercise: 'squat',
      view: 'profil',
      counted: n,
      attempts: n,
      seconds: 60,
    );
    // Thursday 24 December 2026.
    final now = DateTime(2026, 12, 24, 18);

    test('whole weeks, Monday first, days summed, old and future ignored', () {
      final days = activityCalendar(
        [
          at(DateTime(2026, 12, 24, 9), 10),
          at(DateTime(2026, 12, 24, 19), 5),
          at(DateTime(2026, 12, 21, 7), 8), // this Monday
          at(DateTime(2026, 12, 14, 7), 3), // Monday a week before
          at(DateTime(2026, 10, 1), 99), // before the window
        ],
        now,
        2,
      );
      expect(days, hasLength(14));
      expect(days[0], 3); // Monday 14
      expect(days[7], 8); // Monday 21
      expect(days[10], 15); // Thursday 24: two sessions
      expect(days.reduce((a, b) => a + b), 26);
    });

    test('a 12-week window crosses the October daylight-saving change', () {
      final days = activityCalendar(
        [at(DateTime(2026, 10, 26, 8), 7)],
        now,
        12,
      );
      // Monday 5 October is index 0; Monday 26 October is 21 days later.
      expect(days[21], 7);
    });
  });

  group('week comparison', () {
    HistoryEntry at(DateTime d, int n, [double? score]) => HistoryEntry(
      date: d,
      exercise: 'squat',
      view: 'profil',
      counted: n,
      attempts: n,
      seconds: 60,
      meanScore: score,
    );
    final now = DateTime(2026, 12, 24, 18);

    test('last 7 calendar days against the 7 before; future ignored', () {
      final c = WeekComparison.of([
        at(DateTime(2026, 12, 18, 0, 0), 10, 80), // first day of this window
        at(DateTime(2026, 12, 24, 9), 5, 90),
        at(
          DateTime(2026, 12, 17, 23, 59),
          7,
          60,
        ), // last day of the previous one
        at(
          DateTime(2026, 12, 11, 8),
          3,
        ), // first day of the previous one, unscored
        at(DateTime(2026, 12, 10, 8), 100, 10), // too old
        at(DateTime(2026, 12, 24, 20), 50, 10), // later today: not yet
      ], now);
      expect(c.current.reps, 15);
      expect(c.current.sessions, 2);
      expect(c.current.meanScore, 85);
      expect(c.previous.reps, 10);
      expect(c.previous.sessions, 2);
      expect(c.previous.meanScore, 60);
    });

    test('empty history: zeros, no score', () {
      final c = WeekComparison.of(const [], now);
      expect(c.current.reps, 0);
      expect(c.previous.meanScore, isNull);
    });
  });
}
