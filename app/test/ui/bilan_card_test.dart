// The bilan as a PNG card: rendered, saved through the injected writer, no overflow.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/bilan_card.dart';
import 'package:posecoach/ui/summary_screen.dart';
import 'package:posecoach/ui/theme.dart';

void main() {
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  SessionController played() {
    final c = SessionController(thresholds, exercise: 'squat', view: 'profil');
    for (final f in demoFrames('squat', thresholds)) {
      c.process(f, f.t);
    }
    return c;
  }

  for (final size in const [Size(375, 667), Size(430, 932)]) {
    testWidgets(
      'card from the bilan, saved as PNG, at ${size.width.round()} px',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final c = played();
        final saved = <String, List<int>>{};
        await tester.pumpWidget(
          MaterialApp(
            theme: Studio.theme(),
            home: SummaryScreen(
              summary: c.summary(),
              thresholds: thresholds,
              reps: c.reps,
              previous: const [],
              saveImage: (name, png) async {
                saved[name] = png;
                return 'exports/$name';
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Carte du bilan (image)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Carte du bilan (image)'));
        await tester.pumpAndSettle();
        expect(find.byType(BilanCard), findsOneWidget);
        expect(find.text('${c.summary().counted} rép.'), findsOneWidget);
        await tester.runAsync(() async {
          await tester.tap(find.text('Enregistrer l’image'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await tester.pump();
        expect(saved, hasLength(1));
        final png = saved.values.single;
        // PNG signature: the bytes really are an image.
        expect(png.take(4), [0x89, 0x50, 0x4E, 0x47]);
        expect(saved.keys.single, startsWith('bilan_squat_'));
        expect(
          find.textContaining('Image enregistrée : exports/'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
