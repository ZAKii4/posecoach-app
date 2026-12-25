/// Lot 1, F1: history of the sessions, kept on the phone only.
///
/// One JSON line per session in `history.jsonl` (documents folder of the app). Only the numbers
/// of the bilan are stored: no skeleton, no image, no name. A damaged line is skipped.
library;

import 'dart:io';

import 'json_lines.dart';
import 'session_controller.dart';

class HistoryEntry {
  const HistoryEntry({
    required this.date,
    required this.exercise,
    required this.view,
    required this.counted,
    required this.attempts,
    required this.seconds,
    this.strict = false,
    this.targetReps,
    this.setCounts = const [],
    this.meanRangeDeg,
    this.tempo,
    this.meanRegularity,
    this.bestJumpM,
    this.maxLossPct = 0,
    this.mainError,
    this.meanScore,
  });

  factory HistoryEntry.of(SessionSummary s, DateTime date, String view) =>
      HistoryEntry(
        date: date,
        exercise: s.exercise,
        view: view,
        counted: s.counted,
        attempts: s.attempts,
        seconds: s.seconds,
        strict: s.strict,
        targetReps: s.targetReps,
        setCounts: s.setCounts,
        meanRangeDeg: s.meanTempo?.rangeDeg,
        tempo: s.meanTempo?.notation,
        meanRegularity: s.meanRegularity,
        bestJumpM: s.bestJumpM,
        maxLossPct: s.maxLossPct,
        mainError: s.mainError,
        meanScore: s.meanScore?.total,
      );

  factory HistoryEntry.fromJson(Map<String, dynamic> j) => HistoryEntry(
    date: DateTime.parse(j['date'] as String),
    exercise: j['exercise'] as String,
    view: j['view'] as String,
    counted: j['counted'] as int,
    attempts: j['attempts'] as int,
    seconds: (j['seconds'] as num).toDouble(),
    strict: j['strict'] as bool? ?? false,
    targetReps: j['target_reps'] as int?,
    setCounts: [for (final n in j['set_counts'] as List? ?? const []) n as int],
    meanRangeDeg: (j['mean_range_deg'] as num?)?.toDouble(),
    tempo: j['tempo'] as String?,
    meanRegularity: (j['mean_regularity'] as num?)?.toDouble(),
    bestJumpM: (j['best_jump_m'] as num?)?.toDouble(),
    maxLossPct: (j['max_loss_pct'] as num?)?.toDouble() ?? 0,
    mainError: j['main_error'] as String?,
    meanScore: (j['mean_score'] as num?)?.toDouble(),
  );

  final DateTime date;
  final String exercise, view;
  final int counted, attempts;
  final double seconds;
  final bool strict;
  final int? targetReps;
  final List<int> setCounts;
  final double? meanRangeDeg, meanRegularity, bestJumpM;
  final String? tempo, mainError;
  final double maxLossPct;

  /// A5: mean score /100 of the counted repetitions; null for sessions saved before it.
  final double? meanScore;

  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'exercise': exercise,
    'view': view,
    'counted': counted,
    'attempts': attempts,
    'seconds': seconds,
    'strict': strict,
    'target_reps': targetReps,
    'set_counts': setCounts,
    'mean_range_deg': meanRangeDeg,
    'tempo': tempo,
    'mean_regularity': meanRegularity,
    'best_jump_m': bestJumpM,
    'max_loss_pct': maxLossPct,
    'main_error': mainError,
    'mean_score': meanScore,
  };
}

abstract class HistoryStore {
  Future<List<HistoryEntry>> load();
  Future<void> add(HistoryEntry entry);
}

/// A history the user can correct: a failed or mistaken session would otherwise
/// distort the records and trophies for good.
abstract class EditableHistoryStore implements HistoryStore {
  /// Removes one session equal to [entry]; false when none matched.
  Future<bool> remove(HistoryEntry entry);
}

class FileHistoryStore implements EditableHistoryStore {
  FileHistoryStore(this.file);

  final File file;
  late final _lines = JsonLines<HistoryEntry>(
    file,
    encode: (e) => e.toJson(),
    decode: HistoryEntry.fromJson,
  );

  @override
  Future<List<HistoryEntry>> load() => _lines.load();
  @override
  Future<void> add(HistoryEntry entry) => _lines.add(entry);
  @override
  Future<bool> remove(HistoryEntry entry) => _lines.remove(entry);
}

/// A session where nothing was attempted (opened then closed) is not stored.
bool worthKeeping(SessionSummary summary) => summary.attempts > 0;

List<HistoryEntry> newestFirst(List<HistoryEntry> entries) =>
    [...entries]..sort((a, b) => b.date.compareTo(a.date));

class Records {
  const Records(
    this.sessions,
    this.mostReps,
    this.bestRegularity,
    this.bestJumpM,
  );

  final int sessions;
  final int? mostReps;
  final double? bestRegularity, bestJumpM;
}

T? _max<T extends num>(Iterable<T?> values) {
  T? best;
  for (final v in values) {
    if (v != null && (best == null || v > best)) best = v;
  }
  return best;
}

/// Personal records of one exercise.
Records recordsOf(List<HistoryEntry> entries, String exercise) {
  final mine = entries.where((e) => e.exercise == exercise).toList();
  return Records(
    mine.length,
    _max(mine.map((e) => e.counted)),
    _max(mine.map((e) => e.meanRegularity)),
    _max(mine.map((e) => e.bestJumpM)),
  );
}

/// The whole history as CSV, one row per session, oldest first, for analysis on a
/// computer. Empty cells for values that were not measured (never 0 in their place);
/// set counts joined with '+'. Fields with a comma or quote are quoted.
String historyCsv(List<HistoryEntry> entries) {
  const columns = [
    'date',
    'exercise',
    'view',
    'counted',
    'attempts',
    'seconds',
    'strict',
    'target_reps',
    'set_counts',
    'mean_range_deg',
    'tempo',
    'mean_regularity',
    'best_jump_m',
    'max_loss_pct',
    'main_error',
    'mean_score',
  ];
  String cell(Object? v) {
    final s = switch (v) {
      null => '',
      List<dynamic> l => l.join('+'),
      _ => '$v',
    };
    return s.contains(',') || s.contains('"')
        ? '"${s.replaceAll('"', '""')}"'
        : s;
  }

  final rows = [
    columns.join(','),
    for (final e in [...entries]..sort((a, b) => a.date.compareTo(b.date)))
      [for (final c in columns) cell(e.toJson()[c])].join(','),
  ];
  return '${rows.join('\n')}\n';
}
