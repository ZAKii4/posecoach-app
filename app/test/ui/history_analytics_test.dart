// Analytic history: metric series, "Tous" filter, records per exercise, trophies, empty state.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/ui/history_screen.dart';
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

HistoryEntry e(
  int day,
  String exercise,
  int counted, {
  double? score,
  double? range,
}) => HistoryEntry(
  date: DateTime(2026, 12, day, 10),
  exercise: exercise,
  view: 'profil',
  counted: counted,
  attempts: counted,
  seconds: 60,
  meanScore: score,
  meanRangeDeg: range,
);

void main() {
  test('metric series: oldest first, unmeasured sessions left out', () {
    final entries = [
      e(3, 'squat', 10, score: 80),
      e(1, 'squat', 8),
      e(2, 'squat', 9, score: 70, range: 110),
    ];
    expect(metricSeries(entries, HistoryMetric.reps), [8, 9, 10]);
    expect(metricSeries(entries, HistoryMetric.score), [70, 80]);
    expect(metricSeries(entries, HistoryMetric.range), [110]);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('analytic history at ${size.width.round()} px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: HistoryScreen(
            thresholds: thresholds,
            store: _Store([
              e(1, 'squat', 8, score: 70, range: 110),
              e(2, 'squat', 12, score: 91, range: 115),
              e(3, 'dips', 6),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Squat'), findsWidgets);
      expect(find.textContaining('record : 12 répétitions'), findsOneWidget);
      expect(find.text('7 derniers jours'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'Score'),
        100,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_chart')), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Score'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_chart')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Tous'), -100);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tous'));
      await tester.pumpAndSettle();
      expect(find.textContaining('record : 6 répétitions'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('trophy_gallery')),
        100,
      );
      expect(find.text('Première séance'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(r'jours actifs sur les 12 dernières semaines'),
        ),
        findsOneWidget,
      );
      expect(find.text('Score élite'), findsOneWidget);
      expect(find.text('Le 2/12'), findsWidgets); // elite score on 2 December
      expect(
        find.bySemanticsLabel(RegExp('Détente, verrouillé')),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.textContaining('Dips · 6 répétitions'),
        100,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an exercise without sessions shows the empty state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HistoryScreen(store: _Store([]), thresholds: thresholds),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Aucune séance enregistrée pour cet exercice.'),
      findsOneWidget,
    );
    expect(find.byType(CustomPaint), findsWidgets);
  });

  testWidgets(
    'a mistaken session is deleted, records recomputed, undo restores',
    (tester) async {
      final store = _Editable([
        e(2, 'squat', 8, score: 70, range: 110),
        e(3, 'squat', 40, score: 20, range: 30), // counted by mistake
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: HistoryScreen(store: store, thresholds: thresholds),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('record : 40 répétitions'), findsOneWidget);
      final delete = find.byTooltip('Supprimer la séance');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      // Newest first: the mistaken session is the first row.
      await tester.tap(delete.first);
      await tester.pumpAndSettle();
      expect(store.entries.map((x) => x.counted), [8]);
      expect(find.textContaining('Séance supprimée'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(store.entries.map((x) => x.counted), [8, 40]);
      await tester.scrollUntilVisible(find.textContaining('record : '), -200);
      expect(find.textContaining('record : 40 répétitions'), findsOneWidget);
    },
  );

  testWidgets('export the whole history as CSV from the app bar', (
    tester,
  ) async {
    String? written;
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: HistoryScreen(
          store: _Store([e(1, 'squat', 8), e(2, 'dips', 6)]),
          exportCsv: (csv) async {
            written = csv;
            return 'exports/historique.csv';
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Exporter l’historique (CSV)'));
    await tester.pumpAndSettle();
    expect(written!.trim().split('\n'), hasLength(3));
    expect(
      find.text('Historique exporté : exports/historique.csv'),
      findsOneWidget,
    );
  });
}

class _Editable implements EditableHistoryStore {
  _Editable(this.entries);
  final List<HistoryEntry> entries;
  @override
  Future<List<HistoryEntry>> load() async => List.of(entries);
  @override
  Future<void> add(HistoryEntry entry) async => entries.add(entry);
  @override
  Future<bool> remove(HistoryEntry entry) async {
    final i = entries.indexWhere((x) => x.date == entry.date);
    if (i < 0) return false;
    entries.removeAt(i);
    return true;
  }
}
