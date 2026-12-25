// B3: "Priorité n°1", the export (JSON + text) and the redesigned bilan.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/score.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/session/session_report.dart';
import 'package:posecoach/ui/summary_screen.dart';

final t = Thresholds.parse(File('assets/thresholds.json').readAsStringSync());

SessionSummary summary({Map<String, int> errors = const {}, RepScore? score}) =>
    SessionSummary(
      exercise: 'squat',
      counted: 5,
      attempts: 6,
      errorCounts: errors,
      seconds: 75,
      meanScore: score,
    );

void main() {
  test('priority: the most frequent error first', () {
    expect(
      priorityOne(summary(errors: {'trunk': 3, 'depth': 1}), t),
      'Gardez le buste plus droit.',
    );
  });

  test('priority: else the weakest sub-score, posture before control', () {
    const weakControl = RepScore(100, 100, 45, 90, null, 89);
    expect(priorityOne(summary(score: weakControl), t), contains('descente'));
    const allGood = RepScore(100, 100, 90, 90, null, 96);
    expect(priorityOne(summary(score: allGood), t), contains('difficulté'));
  });

  test('JSON and text exports carry the numbers, never an image', () {
    const score = RepScore(100, 100, 45, null, null, 81.5);
    final reps = [
      const SessionRep(0, true, [], 0, 2000000),
      const SessionRep(1, false, ['depth'], 2000000, 4000000),
    ];
    final json = jsonDecode(
      sessionJson(summary(score: score), reps, t, DateTime(2026, 12, 24)),
    ) as Map<String, dynamic>;
    expect(json['counted'], 5);
    expect(json['score']['total'], 81.5);
    expect(json['score']['regularity'], isNull);
    expect((json['reps'] as List)[1]['errors'], ['depth']);
    expect(json.keys, isNot(contains('frames')));
    final text = sessionText(summary(score: score), t);
    expect(text, contains('Score : 82/100'));
    expect(text, contains('Priorité n°1'));
  });

  testWidgets('the bilan shows the score, the priority and exports', (
    tester,
  ) async {
    String? saved;
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: SummaryScreen(
          summary: summary(score: const RepScore(100, 100, 45, 88, null, 88)),
          thresholds: t,
          trace: const [(0, 170.0), (1000000, 95.0), (2000000, 170.0)],
          reps: const [SessionRep(0, true, [], 0, 2000000)],
          saveJson: (name, json) async {
            saved = json;
            return name;
          },
        ),
      ),
    );
    await tester.pumpAndSettle(); // the score ring counts up to its value
    expect(find.text('88'), findsWidgets);
    expect(find.text('Priorité n°1'), findsOneWidget);
    final export = find.text('Exporter la séance (texte + JSON)');
    await tester.scrollUntilVisible(
      export,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(export);
    await tester.pumpAndSettle();
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(jsonDecode(saved!)['exercise'], 'squat');
    expect(clipboard, startsWith('PoseCoach · Squat'));
    expect(find.textContaining('Résumé copié'), findsOneWidget);
  });
}
