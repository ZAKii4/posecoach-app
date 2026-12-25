// Wave 4: score ring and delta, record banner, rep-by-rep timeline that opens the review,
// side-by-side review synchronised by phase, frame stepping and the live gap gauge.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/history.dart';
import 'package:posecoach/session/review.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/angle_curves.dart';
import 'package:posecoach/ui/review_gap.dart';
import 'package:posecoach/ui/review_screen.dart';
import 'package:posecoach/ui/summary_screen.dart';
import 'package:posecoach/ui/theme.dart';

import '../session/session_controller_test.dart' show frameOf;

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );

  SessionController played() {
    final c = SessionController(thresholds, exercise: 'squat', view: 'profil');
    for (final row
        in ((fixture['scenarios'] as Map)['squat'] as Map)['frames'] as List) {
      final t = row[0] as int;
      c.process(frameOf(row[1] as List, t, fixture), t);
    }
    return c;
  }

  test('a clip matched with itself is in phase image by image', () {
    final review = played().review();
    final clip = review.best!;
    final phase = phaseTrack(clip, clip, thresholds, 'squat');
    expect(phase.length, clip.frames.length);
    var low = 0;
    for (var i = 0; i < phase.length; i++) {
      expect(phase[i], isNotNull);
    }
    // The bottom image maps onto the bottom image.
    final angles = [
      for (final f in clip.frames)
        liveAngle(f, 'squat', thresholds.visibilityMin),
    ];
    for (var i = 1; i < angles.length; i++) {
      if ((angles[i] ?? 999) < (angles[low] ?? 999)) low = i;
    }
    expect(
      liveAngle(clip.frames[phase[low]!], 'squat', thresholds.visibilityMin),
      closeTo(angles[low]!, 3),
    );
    expect(review.all.length, greaterThanOrEqualTo(2));
    expect(review.clipFor(review.best!.index), same(review.best));
    expect(review.clipFor(999), isNull);
  });

  test('gap bands follow the review limits', () {
    expect(gapBand(3, 5, 15), 0);
    expect(gapBand(-10, 5, 15), 1);
    expect(gapBand(20, 5, 15), 2);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('bilan at ${size.width.round()} px: ring, delta, record, '
        'timeline opens the review', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = played();
      final summary = c.summary();
      final total = summary.meanScore!.total!;
      final previous = [
        HistoryEntry(
          date: DateTime(2026, 12, 1),
          exercise: 'squat',
          view: 'profil',
          counted: 1,
          attempts: 1,
          seconds: 30,
          meanScore: total - 4,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SummaryScreen(
            summary: summary,
            review: c.review(),
            thresholds: thresholds,
            trace: c.trace,
            reps: c.reps,
            previous: previous,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('record_banner')), findsOneWidget);
      expect(find.text('Nouveau record personnel !'), findsOneWidget);
      expect(find.textContaining('Plus grand volume : 2 rép.'), findsOneWidget);
      expect(find.text('+4 pts'), findsOneWidget);
      expect(find.text('vs dernière séance'), findsOneWidget);
      final timeline = find.byKey(const Key('rep_timeline'));
      await tester.scrollUntilVisible(
        timeline,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('refusée'), findsOneWidget); // attempt #2 is not counted
      await tester.tap(find.text('#3'));
      await tester.pumpAndSettle();
      expect(find.text('Répétition n°3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the first session claims no record and no delta', (
    tester,
  ) async {
    final c = played();
    await tester.pumpWidget(
      MaterialApp(
        home: SummaryScreen(
          summary: c.summary(),
          thresholds: thresholds,
          reps: c.reps,
          previous: const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nouveau record personnel !'), findsNothing);
    expect(find.text('vs dernière séance'), findsNothing);
    // The first session unlocks the first trophy, and says so.
    expect(find.text('Trophée débloqué : Première séance'), findsOneWidget);
  });

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets('side-by-side review at ${size.width.round()} px: phase, '
        'stepping, speeds, live gap', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final review = played().review();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: ReviewScreen(
            clip: review.worst!,
            reference: review.best,
            title: 'Répétition à travailler',
            thresholds: thresholds,
            exercise: 'squat',
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Côte à côte'));
      await tester.pump();
      expect(find.byKey(const Key('side_by_side')), findsOneWidget);
      expect(
        find.text('Référence n°${review.best!.index + 1}'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Image suivante'));
      await tester.pump();
      expect(
        find.text(
          'Image 2 / ${review.worst!.frames.length}',
          findRichText: true,
        ),
        findsNothing,
      ); // the label carries the time too
      expect(find.textContaining('Image 2 / '), findsOneWidget);
      await tester.tap(find.byTooltip('Image précédente'));
      await tester.tap(find.byTooltip('Image précédente'));
      await tester.pump();
      expect(
        find.textContaining('Image ${review.worst!.frames.length} / '),
        findsOneWidget,
      ); // wraps around
      // Both angle curves, phase-matched, with the cursor on the image shown.
      await tester.scrollUntilVisible(
        find.byKey(const Key('angle_curves')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byKey(const Key('angle_curves')),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as AngleCurves;
      expect(painter.inspected, hasLength(review.worst!.frames.length));
      expect(painter.reference.whereType<double>(), isNotEmpty);
      expect(painter.cursor, review.worst!.frames.length - 1);
      await tester.scrollUntilVisible(
        find.text('0,25×'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('0,25×'));
      await tester.pump();
      expect(
        find.textContaining('Écart en direct').evaluate().length +
            find.text('Écart non mesurable sur cette image').evaluate().length,
        1,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('angle curves break on a missing angle instead of inventing one', () {
    final canvas = _Lines();
    AngleCurves(
      inspected: [170, null, 100, 120],
      reference: [null, 150, 140, null],
      cursor: 2,
      target: 90,
    ).paint(canvas, const Size(200, 80));
    // Inspected: only 100→120 has both ends; reference: only 150→140. No segment
    // touches a missing value.
    int count(Color c) =>
        canvas.colours.where((x) => x.toARGB32() == c.toARGB32()).length;
    expect(count(Studio.accent), 1);
    expect(count(Studio.info), 1);
  });
}

class _Lines implements Canvas {
  final colours = <Color>[];
  @override
  void drawLine(Offset p1, Offset p2, Paint paint) => colours.add(paint.color);
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
