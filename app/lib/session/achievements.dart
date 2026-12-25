/// Personal records and technical trophies, computed only from the saved sessions
/// (HistoryStore): nothing is estimated, a trophy is unlocked by a measured session.
/// Limits: `achievements` and `fatigue.vl_warn_pct` in thresholds.json.
library;

import '../core/thresholds.dart';
import 'history.dart';

/// One measure a session can beat; [higher] is better for all of them.
class RecordKind {
  const RecordKind(this.id, this.label, this.of, this.format);
  final String id, label;
  final double? Function(HistoryEntry e) of;
  final String Function(double v) format;
}

final recordKinds = <RecordKind>[
  RecordKind(
    'score',
    'Meilleur score',
    (e) => e.meanScore,
    (v) => '${v.round()}/100',
  ),
  RecordKind(
    'volume',
    'Plus grand volume',
    (e) => e.counted.toDouble(),
    (v) => '${v.round()} rép.',
  ),
  RecordKind(
    'range',
    'Meilleure amplitude',
    (e) => e.meanRangeDeg,
    (v) => '${v.round()}°',
  ),
  RecordKind(
    'jump',
    'Meilleur saut',
    (e) => e.bestJumpM,
    (v) => '${(v * 100).round()} cm',
  ),
  RecordKind(
    'regularity',
    'Meilleure régularité',
    (e) => e.meanRegularity,
    (v) => '${v.round()}/100',
  ),
];

class NewRecord {
  const NewRecord(this.kind, this.value, this.previous);
  final RecordKind kind;
  final double value, previous;

  String get text =>
      '${kind.label} : ${kind.format(value)} (avant ${kind.format(previous)})';
}

/// Records [session] beats among the earlier sessions of the same exercise. The first session
/// of an exercise sets the bar but is not announced as a record (nothing to beat).
List<NewRecord> newRecords(List<HistoryEntry> earlier, HistoryEntry session) {
  final same = [
    for (final e in earlier)
      if (e.exercise == session.exercise) e,
  ];
  final found = <NewRecord>[];
  for (final kind in recordKinds) {
    final value = kind.of(session);
    if (value == null) continue;
    double? best;
    for (final e in same) {
      final v = kind.of(e);
      if (v != null && (best == null || v > best)) best = v;
    }
    if (best != null && value > best) found.add(NewRecord(kind, value, best));
  }
  return found;
}

/// The latest session of the same exercise with a score, before [session]; for the delta.
HistoryEntry? previousScored(List<HistoryEntry> earlier, String exercise) {
  HistoryEntry? last;
  for (final e in earlier) {
    if (e.exercise != exercise || e.meanScore == null) continue;
    if (last == null || e.date.isAfter(last.date)) last = e;
  }
  return last;
}

class Trophy {
  const Trophy(this.id, this.name, this.how, this.unlockedAt);
  final String id, name, how;

  /// Date of the first session that earned it; null while locked.
  final DateTime? unlockedAt;
  bool get unlocked => unlockedAt != null;
}

/// The eight trophies, in display order, each with the first session that earned it.
List<Trophy> trophies(List<HistoryEntry> entries, Thresholds t) {
  double a(String key) => t.value('achievements', key);
  final sorted = [...entries]..sort((x, y) => x.date.compareTo(y.date));
  DateTime? first(bool Function(HistoryEntry e) test) {
    for (final e in sorted) {
      if (test(e)) return e.date;
    }
    return null;
  }

  DateTime? cumulative(bool Function(int sessions, int reps) reached) {
    var sessions = 0, reps = 0;
    for (final e in sorted) {
      sessions++;
      reps += e.counted;
      if (reached(sessions, reps)) return e.date;
    }
    return null;
  }

  final flawless = a('flawless_min_reps');
  return [
    Trophy(
      'first',
      'Première séance',
      'Terminer une séance',
      first((_) => true),
    ),
    Trophy(
      'flawless',
      'Série sans faute',
      'Au moins ${flawless.round()} répétitions, toutes comptées, sans conseil',
      first(
        (e) =>
            e.counted >= flawless &&
            e.counted == e.attempts &&
            e.mainError == null,
      ),
    ),
    Trophy(
      'elite',
      'Score élite',
      'Score moyen d’au moins ${a('elite_score').round()}/100',
      first((e) => (e.meanScore ?? 0) >= a('elite_score')),
    ),
    Trophy(
      'metronome',
      'Métronome',
      'Régularité (DTW) d’au moins ${a('metronome_regularity').round()}/100',
      first((e) => (e.meanRegularity ?? 0) >= a('metronome_regularity')),
    ),
    Trophy(
      'tempo',
      'Contrôle du tempo',
      'Au moins ${a('tempo_min_reps').round()} répétitions en gardant la vitesse '
          '(perte < ${t.value('fatigue', 'vl_warn_pct').round()} %)',
      first(
        (e) =>
            e.counted >= a('tempo_min_reps') &&
            e.maxLossPct > 0 &&
            e.maxLossPct < t.value('fatigue', 'vl_warn_pct'),
      ),
    ),
    Trophy(
      'jump',
      'Détente',
      'Un saut mesuré d’au moins ${(a('jump_m') * 100).round()} cm',
      first((e) => (e.bestJumpM ?? 0) >= a('jump_m')),
    ),
    Trophy(
      'regular',
      '${a('sessions').round()} séances',
      'Terminer ${a('sessions').round()} séances',
      cumulative((n, _) => n >= a('sessions')),
    ),
    Trophy(
      'hundred',
      'Cap des ${a('total_reps').round()} répétitions',
      '${a('total_reps').round()} répétitions comptées au total',
      cumulative((_, reps) => reps >= a('total_reps')),
    ),
  ];
}

/// Most repetitions in one saved session of [exercise]; null when there is none (a first
/// session beats nothing: no record is announced then).
int? bestCount(List<HistoryEntry> entries, String exercise) {
  int? best;
  for (final e in entries) {
    if (e.exercise == exercise && (best == null || e.counted > best)) {
      best = e.counted;
    }
  }
  return best;
}
