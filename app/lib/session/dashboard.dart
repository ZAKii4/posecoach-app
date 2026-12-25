/// Home dashboard, computed only from the saved sessions (no invented figure): active-day
/// streak, repetitions over 7 days, mean score over 7 days, the latest personal record.
library;

import 'history.dart';
import 'session_controller.dart';

class Dashboard {
  const Dashboard({
    required this.sessions,
    required this.streakDays,
    required this.reps7d,
    this.bestStreakDays = 0,
    this.meanScore7d,
    this.lastRecord,
  });

  final int sessions, streakDays, reps7d;

  /// Longest run of consecutive active days in the whole history.
  final int bestStreakDays;

  /// Mean of the session scores of the last 7 days; null if none was scored.
  final double? meanScore7d;

  /// The newest session that beat the previous best repetitions of its exercise.
  final ({String exercise, int reps, DateTime date})? lastRecord;

  bool get empty => sessions == 0;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  factory Dashboard.of(List<HistoryEntry> entries, DateTime now) {
    final today = _day(now);
    final days = {for (final e in entries) _day(e.date)};
    // Streak: consecutive active days ending today, or yesterday (today not trained yet).
    // Calendar days, not 24 h steps: a 23 h day (DST) must not skip a date.
    DateTime before(DateTime d, int n) => DateTime(d.year, d.month, d.day - n);
    var cursor = days.contains(today) ? today : before(today, 1);
    var streak = 0;
    while (days.contains(cursor)) {
      streak++;
      cursor = before(cursor, 1);
    }
    var bestStreak = 0, run = 0;
    DateTime? previous;
    for (final d in days.toList()..sort()) {
      run = previous != null && before(d, 1) == previous ? run + 1 : 1;
      if (run > bestStreak) bestStreak = run;
      previous = d;
    }
    final weekStart = before(today, 6);
    final week = [
      for (final e in entries)
        if (!_day(e.date).isBefore(weekStart) && !e.date.isAfter(now)) e,
    ];
    final scores = [for (final e in week) ?e.meanScore];
    final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));
    final best = <String, int>{};
    ({String exercise, int reps, DateTime date})? record;
    for (final e in sorted) {
      final previous = best[e.exercise];
      if (previous != null && e.counted > previous) {
        record = (exercise: e.exercise, reps: e.counted, date: e.date);
      }
      if (previous == null || e.counted > previous) {
        best[e.exercise] = e.counted;
      }
    }
    return Dashboard(
      sessions: entries.length,
      streakDays: streak,
      bestStreakDays: bestStreak,
      reps7d: week.fold(0, (sum, e) => sum + e.counted),
      meanScore7d: scores.isEmpty
          ? null
          : scores.reduce((a, b) => a + b) / scores.length,
      lastRecord: record,
    );
  }
}

/// A one-tap workout preset of `presets` in thresholds.json.
class Preset {
  const Preset(this.id, this.name, this.plan);

  final String id, name;
  final WorkoutPlan plan;

  static List<Preset> all(Map<String, dynamic> config) => [
    for (final p in (config['presets'] as List).cast<Map<String, dynamic>>())
      Preset(
        p['id'] as String,
        p['name'] as String,
        WorkoutPlan(
          targetReps: (p['target_reps'] as num?)?.round(),
          sets: (p['sets'] as num).round(),
          restS: (p['rest_s'] as num).round(),
          strict: p['strict'] as bool,
        ),
      ),
  ];
}

/// Repetitions per day over the last [weeks] whole weeks ending with the week of [now],
/// Monday first: index 0 is the Monday [weeks]-1 weeks ago, the last index is today's
/// Sunday (days after today are 0). Local calendar days.
List<int> activityCalendar(
  List<HistoryEntry> entries,
  DateTime now,
  int weeks,
) {
  final today = DateTime(now.year, now.month, now.day);
  // Calendar days, like everywhere else here (no 24 h steps).
  final monday = DateTime(
    today.year,
    today.month,
    today.day - (today.weekday - 1),
  );
  final first = DateTime(
    monday.year,
    monday.month,
    monday.day - 7 * (weeks - 1),
  );
  final days = List<int>.filled(7 * weeks, 0);
  for (final e in entries) {
    final d = DateTime(e.date.year, e.date.month, e.date.day);
    // Calendar-day difference, safe across daylight-saving changes.
    final i = DateTime.utc(
      d.year,
      d.month,
      d.day,
    ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
    if (i >= 0 && i < days.length) days[i] += e.counted;
  }
  return days;
}

/// The last 7 days against the 7 before, from saved sessions only.
class WeekComparison {
  const WeekComparison(this.current, this.previous);

  final WeekTotals current, previous;

  factory WeekComparison.of(List<HistoryEntry> entries, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    WeekTotals window(int weeksAgo) {
      // Calendar-day bounds (built from y/m/d, so daylight saving cannot shift them).
      final start = DateTime(
        today.year,
        today.month,
        today.day - 6 - 7 * weeksAgo,
      );
      final end = DateTime(
        today.year,
        today.month,
        today.day + 1 - 7 * weeksAgo,
      );
      final inside = [
        for (final e in entries)
          if (!e.date.isBefore(start) &&
              e.date.isBefore(end) &&
              !e.date.isAfter(now))
            e,
      ];
      final scores = [for (final e in inside) ?e.meanScore];
      return WeekTotals(
        sessions: inside.length,
        reps: inside.fold(0, (s, e) => s + e.counted),
        meanScore: scores.isEmpty
            ? null
            : scores.reduce((a, b) => a + b) / scores.length,
      );
    }

    return WeekComparison(window(0), window(1));
  }
}

class WeekTotals {
  const WeekTotals({
    required this.sessions,
    required this.reps,
    this.meanScore,
  });

  final int sessions, reps;

  /// Null when no session of the window was scored.
  final double? meanScore;
}
