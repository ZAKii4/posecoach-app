// The 7-day repetition goal on the home dashboard.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/session/dashboard.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/ui/dashboard_header.dart';
import 'package:posecoach/ui/theme.dart';

void main() {
  final now = DateTime(2026, 12, 24, 18);
  HistoryEntry e(int daysAgo, int counted) => HistoryEntry(
    date: now.subtract(Duration(days: daysAgo)),
    exercise: 'squat',
    view: 'profil',
    counted: counted,
    attempts: counted,
    seconds: 60,
  );
  Future<void> show(WidgetTester tester, List<HistoryEntry> h, int goal) =>
      tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: Scaffold(
            body: DashboardHeader(
              dashboard: Dashboard.of(h, now),
              weeklyGoal: goal,
            ),
          ),
        ),
      );

  testWidgets('counts the last 7 days only and says what is left', (
    tester,
  ) async {
    // 30 + 6 within 7 days; 50 ten days ago does not count.
    await show(tester, [e(10, 50), e(3, 30), e(0, 6)], 100);
    await tester.pumpAndSettle();
    expect(
      find.text('Objectif 7 jours : 36 / 100 rép. · encore 64'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Objectif des 7 jours : 36 répétitions sur 100'),
      findsOneWidget,
    );
  });

  testWidgets('reached, then no card without a goal', (tester) async {
    await show(tester, [e(1, 60), e(0, 50)], 100);
    await tester.pumpAndSettle();
    expect(find.textContaining('atteint ✓ (110 / 100 rép.)'), findsOneWidget);
    await show(tester, [e(1, 60)], 0);
    await tester.pumpAndSettle();
    expect(find.textContaining('Objectif'), findsNothing);
  });

  testWidgets('tiles, goal and record cards open the history', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: Scaffold(
          body: DashboardHeader(
            dashboard: Dashboard.of([e(2, 8), e(0, 12)], now),
            weeklyGoal: 100,
            onOpen: () => opened++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('RÉP. 7 J'));
    await tester.tap(find.textContaining('Objectif 7 jours'));
    await tester.tap(find.textContaining('Dernier record'));
    expect(opened, 3);
    expect(
      find.bySemanticsLabel(RegExp('^Ouvrir l’historique')),
      findsOneWidget,
    );
  });
}
