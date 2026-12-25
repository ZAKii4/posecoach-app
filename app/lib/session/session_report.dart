/// B3: what the bilan says first, and the session exported as text and JSON (no video,
/// no image: numbers only, like the history).
library;

import 'dart:convert';

import '../coaching/score.dart';
import '../core/thresholds.dart';
import 'advice.dart';
import 'session_controller.dart';

const _exerciseNames = {
  'squat': 'Squat',
  'dips': 'Dips',
  'jump_squat': 'Jump squat',
};

/// Advice for a weak sub-score (below `score.weak_part`), in the order a coach would fix them.
const _partAdvice = {
  'posture': 'Soigne la posture avant d’ajouter des répétitions.',
  'amplitude': 'Va chercher toute l’amplitude à chaque répétition.',
  'symmetry': 'Charge les deux jambes de la même façon.',
  'control': 'Ralentis la descente : vise une seconde.',
  'regularity': 'Garde le même geste d’une répétition à l’autre.',
};

/// "Priorité n°1": the most frequent error, else the weakest sub-score, else a compliment.
String priorityOne(SessionSummary summary, Thresholds t) {
  final main = summary.mainError;
  if (main != null) return advice[main] ?? main;
  final parts = summary.meanScore?.parts;
  if (parts != null) {
    final weak = t.value('score', 'weak_part');
    for (final name in _partAdvice.keys) {
      final v = parts[name];
      if (v != null && v < weak) return _partAdvice[name]!;
    }
  }
  return 'Rien à corriger : augmente la difficulté (plus de répétitions ou de séries).';
}

double? _round(double? v, [int digits = 1]) =>
    v == null ? null : double.parse(v.toStringAsFixed(digits));

Map<String, Object?> _score(RepScore? s) => s == null
    ? {}
    : {
        'total': _round(s.total),
        for (final e in s.parts.entries) e.key: _round(e.value),
      };

/// The session as JSON: summary, score and one line per attempt.
String sessionJson(
  SessionSummary summary,
  List<SessionRep> reps,
  Thresholds t,
  DateTime date,
) => const JsonEncoder.withIndent(' ').convert({
  'app': 'PoseCoach',
  'date': date.toIso8601String(),
  'exercise': summary.exercise,
  'counted': summary.counted,
  'attempts': summary.attempts,
  'seconds': _round(summary.seconds),
  'strict': summary.strict,
  'set_counts': summary.setCounts,
  'score': _score(summary.meanScore),
  'priority': priorityOne(summary, t),
  'errors': summary.errorCounts,
  'reps': [
    for (final r in reps)
      {
        'index': r.index,
        'counted': r.counted,
        'errors': r.errors,
        'duration_s': _round((r.endT - r.startT) / 1e6, 2),
        'min_angle': _round(r.tempo?.minAngle),
        'descent_s': _round(r.tempo?.descentS, 2),
        'score': _score(r.score),
      },
  ],
});

/// A short text to paste in a message.
String sessionText(SessionSummary summary, Thresholds t) {
  final name = _exerciseNames[summary.exercise] ?? summary.exercise;
  final total = summary.meanScore?.total;
  final lines = [
    'PoseCoach · $name',
    '${summary.counted} répétitions (${summary.attempts} tentatives), '
        '${(summary.seconds / 60).floor()} min ${(summary.seconds % 60).round()} s',
    if (total != null) 'Score : ${total.round()}/100',
    if (summary.meanScore case final s?)
      for (final e in s.parts.entries)
        if (e.value != null) '  ${scoreLabels[e.key]} : ${e.value!.round()}',
    'Priorité n°1 : ${priorityOne(summary, t)}',
  ];
  return lines.join('\n');
}
