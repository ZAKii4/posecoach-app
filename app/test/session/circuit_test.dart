// R4: circuits read from the config, their progress, the consolidated bilan, and the
// screen that chains exercises, announces and counts down the rests.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/score.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/circuit_screen.dart';

class _Voice implements Voice {
  final said = <String>[];
  @override
  Future<void> speak(String sentence) async => said.add(sentence);
  @override
  Future<void> stop() async {}
}

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  SessionSummary bilan(String exercise, int counted, {RepScore? score}) =>
      SessionSummary(
        exercise: exercise,
        counted: counted,
        attempts: counted + 1,
        errorCounts: const {'trunk': 1},
        seconds: 30,
        meanScore: score,
      );

  test('the three programs come from the config', () {
    final all = Circuit.all(thresholds);
    expect(all.map((c) => c.id), ['complet', 'jambes', 'express']);
    final full = all.first;
    expect(full.exercises.map((s) => s.exercise), [
      'squat',
      'dips',
      'jump_squat',
    ]);
    expect(full.steps[1].isRest, isTrue);
    expect(full.steps[1].restS, 45);
    expect(full.totalReps, 24);
  });

  test('a run walks the steps and merges the bilans', () {
    final run = CircuitRun(Circuit.all(thresholds).first);
    expect(run.progress, 0);
    run.complete(
      summary: bilan(
        'squat',
        10,
        score: const RepScore(100, 80, 50, 90, null, 85),
      ),
    );
    expect(run.nextExercise?.exercise, 'dips');
    run.complete(restedS: 30);
    run.complete(
      summary: bilan(
        'dips',
        6,
        score: const RepScore(60, 100, null, 70, null, 75),
      ),
    );
    run.complete(restedS: 45);
    run.complete(summary: bilan('jump_squat', 4));
    expect(run.done, isTrue);
    expect(run.progress, 1);
    final t = run.totals;
    expect(t.counted, 20);
    expect(t.target, 24);
    expect(t.attempts, 23);
    expect(t.seconds, 3 * 30 + 30 + 45);
    expect(t.errorCounts, {'trunk': 3});
    // Weighted by counted reps: (100*10 + 60*6) / 16.
    expect(t.meanScore!.amplitude, closeTo(85, 1e-12));
    expect(t.meanScore!.control, closeTo(50, 1e-12)); // measured on squats only
    expect(t.meanScore!.symmetry, isNull);
  });

  testWidgets(
    'the circuit screen announces, rests, chains and ends on a bilan',
    (tester) async {
      final voice = _Voice();
      final started = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CircuitScreen(
            circuit: Circuit.all(thresholds).first,
            thresholds: thresholds,
            voice: voice,
            sessionBuilder: (step, view, done) {
              started.add(step.exercise!);
              return Center(
                child: FilledButton(
                  onPressed: () => done(bilan(step.exercise!, step.reps)),
                  child: Text('fin ${step.exercise}'),
                ),
              );
            },
          ),
        ),
      );
      expect(find.text('Prépare-toi'), findsOneWidget);
      expect(voice.said.last, 'Prochain exercice : Squat, 10 répétitions.');
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('fin squat'), findsOneWidget);
      expect(find.text('Étape 1/5'), findsOneWidget);

      await tester.tap(find.text('fin squat'));
      await tester.pump();
      expect(find.text('Repos'), findsOneWidget);
      expect(
        voice.said.last,
        'Repos 45 secondes. Prochain exercice : Dips, 8 répétitions.',
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('42'), findsOneWidget);
      await tester.tap(find.text('Passer le repos'));
      await tester.pump();
      expect(voice.said.last, 'C’est parti : Dips, 8 répétitions !');
      await tester.tap(find.text('fin dips'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 45)); // the whole rest runs out
      await tester.tap(find.text('fin jump_squat'));
      await tester.pump();

      expect(started, ['squat', 'dips', 'jump_squat']);
      expect(voice.said.last, 'Circuit terminé. Bravo !');
      expect(find.text('Bilan du circuit'), findsOneWidget);
      expect(find.text('24 répétitions sur 24 visées'), findsOneWidget);
      expect(find.text('Terminé'), findsOneWidget);
    },
  );

  testWidgets('the picker lists the programs and opens the chosen one', (
    tester,
  ) async {
    Circuit? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: CircuitPickerScreen(
          thresholds: thresholds,
          open: (c) => chosen = c,
        ),
      ),
    );
    expect(find.text('Complet 3 exercices'), findsOneWidget);
    expect(find.text('Express 5 min'), findsOneWidget);
    await tester.tap(find.text('Jambes & explosivité'));
    expect(chosen?.id, 'jambes');
  });
}
