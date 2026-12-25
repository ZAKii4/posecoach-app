/// R4: guided circuits (several exercises in a row with rests), read from
/// `circuits` in thresholds.json, and their consolidated result.
library;

import '../coaching/score.dart';
import '../core/thresholds.dart';
import 'session_controller.dart';

/// One step: an exercise with a target, or a rest.
class CircuitStep {
  const CircuitStep.exercise(String this.exercise, this.reps) : restS = 0;
  const CircuitStep.rest(this.restS) : exercise = null, reps = 0;

  final String? exercise;
  final int reps, restS;

  bool get isRest => exercise == null;
}

class Circuit {
  const Circuit(this.id, this.name, this.view, this.steps);

  final String id, name, view;
  final List<CircuitStep> steps;

  List<CircuitStep> get exercises => [
    for (final s in steps)
      if (!s.isRest) s,
  ];

  int get totalReps => exercises.fold(0, (sum, s) => sum + s.reps);

  /// Every program of `circuits.programs`.
  static List<Circuit> all(Thresholds thresholds) {
    final programs =
        (thresholds.data['circuits'] as Map<String, dynamic>)['programs']
            as List;
    return [
      for (final p in programs.cast<Map<String, dynamic>>())
        Circuit(p['id'] as String, p['name'] as String, p['view'] as String, [
          for (final s in (p['steps'] as List).cast<Map<String, dynamic>>())
            s.containsKey('exercise')
                ? CircuitStep.exercise(
                    s['exercise'] as String,
                    (s['reps'] as num).round(),
                  )
                : CircuitStep.rest((s['rest_s'] as num).round()),
        ]),
    ];
  }
}

/// The run of a circuit: where we are and the bilan of each finished exercise.
class CircuitRun {
  CircuitRun(this.circuit);

  final Circuit circuit;
  int index = 0;
  final List<(CircuitStep, SessionSummary)> results = [];
  double restSeconds = 0;

  CircuitStep? get current =>
      index < circuit.steps.length ? circuit.steps[index] : null;

  /// The next exercise after the current step, if any (announced during a rest).
  CircuitStep? get nextExercise {
    for (var i = index + 1; i < circuit.steps.length; i++) {
      if (!circuit.steps[i].isRest) return circuit.steps[i];
    }
    return null;
  }

  bool get done => current == null;

  /// Share of the steps already finished, 0 to 1.
  double get progress => index / circuit.steps.length;

  /// Ends the current step: the bilan of an exercise, or the time actually rested.
  void complete({SessionSummary? summary, double restedS = 0}) {
    final step = current;
    if (step == null) return;
    if (!step.isRest && summary != null) results.add((step, summary));
    if (step.isRest) restSeconds += restedS;
    index++;
  }

  CircuitTotals get totals => CircuitTotals.of(results, restSeconds);
}

class CircuitTotals {
  const CircuitTotals(
    this.counted,
    this.target,
    this.attempts,
    this.seconds,
    this.atypical,
    this.errorCounts,
    this.meanScore,
  );

  final int counted, target, attempts, atypical;

  /// Exercise time plus rests.
  final double seconds;
  final Map<String, int> errorCounts;

  /// Each sub-score averaged over the blocks, weighted by their counted repetitions; a
  /// sub-score measured in no block stays null.
  final RepScore? meanScore;

  static CircuitTotals of(
    List<(CircuitStep, SessionSummary)> results,
    double restSeconds,
  ) {
    final errors = <String, int>{};
    for (final (_, s) in results) {
      for (final e in s.errorCounts.entries) {
        errors[e.key] = (errors[e.key] ?? 0) + e.value;
      }
    }
    double? weighted(double? Function(RepScore) part) {
      var sum = 0.0, weight = 0;
      for (final (_, s) in results) {
        final v = s.meanScore == null ? null : part(s.meanScore!);
        if (v != null && s.counted > 0) {
          sum += v * s.counted;
          weight += s.counted;
        }
      }
      return weight == 0 ? null : sum / weight;
    }

    final scored = results.any((r) => r.$2.meanScore != null);
    return CircuitTotals(
      results.fold(0, (n, r) => n + r.$2.counted),
      results.fold(0, (n, r) => n + r.$1.reps),
      results.fold(0, (n, r) => n + r.$2.attempts),
      results.fold(restSeconds, (n, r) => n + r.$2.seconds),
      results.fold(0, (n, r) => n + r.$2.atypicalReps),
      errors,
      scored
          ? RepScore(
              weighted((s) => s.amplitude),
              weighted((s) => s.posture),
              weighted((s) => s.control),
              weighted((s) => s.regularity),
              weighted((s) => s.symmetry),
              weighted((s) => s.total),
            )
          : null,
    );
  }
}
