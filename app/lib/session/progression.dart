/// Lot 3, F10: next target from the history of the same exercise (progressive overload).
///
/// From the newest session of the exercise:
/// - every set at its target and no fatigue alert (max velocity loss below `fatigue.vl_alert_pct`):
///   target + `progression.step_reps`;
/// - a missed set or a fatigue alert: same target; missed in the two newest sessions: target - step;
/// - a free session (no target): its best set.
/// Always within `progression.min_reps` .. `max_reps`. Concept: docs/vision/F10-progression.md.
library;

import '../core/thresholds.dart';
import 'history.dart';

class Suggestion {
  const Suggestion(this.targetReps, this.reason);

  final int targetReps;

  /// One sentence for the home screen.
  final String reason;
}

bool _missed(HistoryEntry e) {
  final target = e.targetReps;
  return target != null &&
      (e.setCounts.isEmpty || e.setCounts.any((n) => n < target));
}

Suggestion? suggest(
  List<HistoryEntry> entries,
  String exercise,
  Thresholds thresholds,
) {
  final mine = entries.where((e) => e.exercise == exercise).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  if (mine.isEmpty) return null;
  final step = thresholds.value('progression', 'step_reps').round();
  final low = thresholds.value('progression', 'min_reps').round();
  final high = thresholds.value('progression', 'max_reps').round();
  int bounded(int n) => n.clamp(low, high);
  final last = mine.first;
  final target = last.targetReps;
  if (target == null) {
    final best = last.setCounts.isEmpty
        ? last.counted
        : last.setCounts.reduce((a, b) => a > b ? a : b);
    return Suggestion(
      bounded(best),
      'Votre meilleure série libre : $best répétitions.',
    );
  }
  final sets = last.setCounts.join(' · ');
  if (_missed(last)) {
    if (mine.length > 1 && _missed(mine[1])) {
      return Suggestion(
        bounded(target - step),
        'Objectif de $target manqué deux séances de suite ($sets) : un peu moins.',
      );
    }
    return Suggestion(
      bounded(target),
      'Objectif de $target pas atteint ($sets) : on le garde.',
    );
  }
  if (last.maxLossPct >= thresholds.value('fatigue', 'vl_alert_pct')) {
    return Suggestion(
      bounded(target),
      'Objectif atteint, mais avec ${last.maxLossPct.round()} % de vitesse perdue : on le garde.',
    );
  }
  return Suggestion(
    bounded(target + step),
    'Objectif de $target atteint à chaque série ($sets), sans fatigue : $step de plus.',
  );
}
