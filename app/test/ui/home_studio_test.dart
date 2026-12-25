// Studio home: dashboard header, live exercise preview, one-tap presets, two phone sizes.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/ui/exercise_preview.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Store implements HistoryStore {
  _Store(this.entries);
  final List<HistoryEntry> entries;
  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);
  @override
  Future<void> add(HistoryEntry entry) async => entries.add(entry);
}

void main() {
  test('key pose: the deepest image of the demonstration', () {
    final squat = keyPose('squat', thresholds)!;
    final dips = keyPose('dips', thresholds)!;
    expect(squat.landmarks[23].y, greaterThan(0));
    expect(dips.landmarks[11].y, greaterThan(0));
    expect(keyPose('auto', thresholds), isNull);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('home at ${size.width.round()} px: empty welcome, preview, '
        'presets set the plan', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: HomeScreen(thresholds: thresholds, history: _Store([])),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Première séance'), findsOneWidget);
      expect(find.text('Quadriceps · fessiers · ischios'), findsOneWidget);
      expect(find.text('Vue conseillée : de profil'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Force 5×5'), 100);
      await tester.ensureVisible(find.text('Force 5×5'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Force 5×5'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Objectif : 5 × 5'), -100);
      expect(find.text('Objectif : 5 × 5'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Strict Technique'), 100);
      await tester.ensureVisible(find.text('Strict Technique'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strict Technique'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'Strict Technique'),
            )
            .selected,
        isTrue,
      );
      await tester.scrollUntilVisible(
        find.text('Objectif : 3 × 8 (strict)'),
        -100,
      );
      await tester.scrollUntilVisible(find.text('Dips'), -100);
      await tester.ensureVisible(find.text('Dips'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dips'));
      await tester.pumpAndSettle();
      expect(find.text('Triceps · pectoraux · épaules'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('home with a real history shows the dashboard and the record', (
    tester,
  ) async {
    final today = DateTime.now();
    // Midnight: never in the future, whatever the hour the test runs at.
    DateTime daysAgo(int n) => DateTime(today.year, today.month, today.day - n);
    HistoryEntry e(DateTime d, int counted, double? score) => HistoryEntry(
      date: d,
      exercise: 'squat',
      view: 'profil',
      counted: counted,
      attempts: counted,
      seconds: 60,
      meanScore: score,
    );
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: HomeScreen(
          thresholds: thresholds,
          history: _Store([e(daysAgo(1), 7, 80), e(daysAgo(0), 9, 90)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 jours'), findsOneWidget); // two active days in a row
    expect(find.text('16'), findsOneWidget); // repetitions over 7 days
    expect(find.text('85 /100'), findsOneWidget); // mean score over 7 days
    expect(
      find.textContaining('Dernier record : Squat, 9 répétitions'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
