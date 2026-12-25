// E5: a finished test is saved, compared, followed; everything can be undone.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/test_results.dart';
import 'package:posecoach/ui/home_screen.dart';
import 'package:posecoach/ui/performance_test_screen.dart';
import 'package:posecoach/ui/test_progress_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class MemoryTests implements TestResultStore {
  MemoryTests([List<TestResult>? start]) : all = [...?start];
  final List<TestResult> all;
  @override
  Future<List<TestResult>> load() async => [...all];
  @override
  Future<void> add(TestResult r) async => all.add(r);
  @override
  Future<bool> remove(TestResult r) async => all.remove(r);
}

/// Invented values, for the screens only.
List<TestResult> sampleTests() => [
  for (final (i, n) in const [11, 12, 12, 14].indexed)
    TestResult.chairStand(DateTime(2026, 11, 2 + 9 * i), stands: n),
  for (final (i, k) in const [96.0, 91.0, 84.0].indexed)
    TestResult.mobility(
      DateTime(2026, 11, 4 + 12 * i),
      knee: k,
      shin: 26 + 2.0 * i,
      trunk: i == 1 ? null : 41,
    ),
];

void main() {
  Widget app(Widget home) => MaterialApp(theme: Studio.theme(), home: home);

  testWidgets('a mobility test is saved with its comparison', (tester) async {
    final store = MemoryTests([
      TestResult.mobility(DateTime(2026, 11), knee: 120),
    ]);
    await tester.pumpWidget(
      app(
        PerformanceTestScreen(
          test: PerformanceTest.mobility,
          thresholds: thresholds,
          source: ReplaySource(
            demoFrames('squat', thresholds, reps: 6),
            speed: 1e6,
          ),
          results: store,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    expect(store.all, hasLength(2));
    expect(find.textContaining('Résultat enregistré.'), findsOneWidget);
    expect(
      find.textContaining('plus profond que la dernière fois'),
      findsOneWidget,
    );
  });

  testWidgets('a chair stand test stopped early is not saved, and says so', (
    tester,
  ) async {
    final store = MemoryTests();
    await tester.pumpWidget(
      app(
        PerformanceTestScreen(
          test: PerformanceTest.chairStand,
          thresholds: thresholds,
          // Six squats: a few seconds, not the 30 of the test.
          source: ReplaySource(
            demoFrames('squat', thresholds, reps: 6),
            speed: 1e6,
          ),
          results: store,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pumpAndSettle();
    expect(store.all, isEmpty);
    expect(find.textContaining('non enregistré'), findsOneWidget);
  });

  testWidgets('follow-up: trend, change, metric, delete and undo', (
    tester,
  ) async {
    final store = MemoryTests(sampleTests());
    await tester.pumpWidget(
      app(TestProgressScreen(store: store, thresholds: thresholds)),
    );
    await tester.pumpAndSettle();
    expect(find.text('14'), findsOneWidget);
    expect(find.text('2 levers de plus que la dernière fois.'), findsOneWidget);
    expect(find.text('7° plus profond que la dernière fois.'), findsOneWidget);
    await tester.ensureVisible(find.text('Tibia'));
    await tester.tap(find.text('Tibia'));
    await tester.pump();
    expect(find.byKey(const Key('trend_shin')), findsOneWidget);
    expect(find.textContaining('Stable'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byTooltip('Supprimer le résultat').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byTooltip('Supprimer le résultat').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Supprimer le résultat').first);
    await tester.pumpAndSettle();
    expect(store.all, hasLength(6));
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(store.all, hasLength(7));
  });

  testWidgets('home leads to the follow-up', (tester) async {
    await tester.pumpWidget(
      app(HomeScreen(thresholds: thresholds, tests: MemoryTests())),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Suivi des tests'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Suivi des tests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suivi des tests'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun test terminé pour l’instant.'), findsOneWidget);
  });
}
