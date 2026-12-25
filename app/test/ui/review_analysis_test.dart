// E4: jump to the key instants, shoulder path against the reference, speed profile.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/coaching/rep_analysis.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/review.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/review_analysis.dart';
import 'package:posecoach/ui/review_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

/// The demonstration squat, and the same one 30 % slower whose trunk leans up to 25° more.
/// Synthetic: no recording of a person.
(ReviewClip leaning, ReviewClip clean) twoReps() {
  // The demonstration loops over three squats: the first one.
  final all = demoFrames('squat', thresholds);
  final frames = all.sublist(0, all.length ~/ 3);
  final base = analyse(frames, 'squat', thresholds).angles;
  final high = base.whereType<double>().reduce(math.max);
  final low = base.whereType<double>().reduce(math.min);
  PoseFrame lean(PoseFrame f, double angle) {
    final a = 25 * (high - angle) / (high - low) * math.pi / 180;
    final hip = f.landmarks[23];
    Landmark turned(Landmark p) {
      final x = (p.x - hip.x) * f.width, y = (p.y - hip.y) * f.height;
      return Landmark(
        hip.x + (x * math.cos(a) - y * math.sin(a)) / f.width,
        hip.y + (x * math.sin(a) + y * math.cos(a)) / f.height,
        p.z,
        p.v,
      );
    }

    return PoseFrame(
      (f.t * 1.3).round(),
      [
        for (var i = 0; i < 33; i++)
          i < 23 ? turned(f.landmarks[i]) : f.landmarks[i],
      ],
      f.width,
      f.height,
    );
  }

  SessionRep rep(int i, List<PoseFrame> f) =>
      SessionRep(i, true, const [], f.first.t, f.last.t);
  final slow = [for (final (i, f) in frames.indexed) lean(f, base[i]!)];
  return (
    ReviewClip(1, rep(1, slow), slow),
    ReviewClip(0, rep(0, frames), frames),
  );
}

Widget screen({bool reference = true}) {
  final (leaning, clean) = twoReps();
  return MaterialApp(
    theme: Studio.theme(),
    home: ReviewScreen(
      clip: leaning,
      reference: reference ? clean : null,
      title: 'Revue',
      thresholds: thresholds,
      exercise: 'squat',
    ),
  );
}

void main() {
  test('texts: side, height, direction of the speed', () {
    expect(shiftText((0.12, -0.03)), 'Épaules : 0,12 à droite, 0,03 plus haut');
    expect(shiftText((-0.1, 0.2)), 'Épaules : 0,10 à gauche, 0,20 plus bas');
    expect(shiftText((0, 0)), 'Épaules : même position');
    expect(shiftText(null), contains('non visibles'));
    expect(speedText(-84.6), '85 °/s en descendant');
    expect(speedText(12), '12 °/s en remontant');
    expect(speedText(null), contains('non mesurable'));
  });

  test('leaning more: the widest shift is in the low part, to the front', () {
    final (leaning, clean) = twoReps();
    final a = analyse(leaning.frames, 'squat', thresholds);
    final b = analyse(clean.frames, 'squat', thresholds);
    final r = compare(a, b, phaseTrack(leaning, clean, thresholds, 'squat'));
    expect(a.angles[r.widest!]! - a.angles[a.bottom!]!, lessThan(15));
    expect(r.shifts[r.widest!]!.$1, greaterThan(0.2)); // faces right
    // 30 % slower: the peak speeds drop by as much.
    expect(
      a.speeds[a.fastestDown!]! / b.speeds[b.fastestDown!]!,
      closeTo(1 / 1.3, 0.02),
    );
  });

  testWidgets('the chips stop the replay on the instant they name', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    final (leaning, clean) = twoReps();
    final a = analyse(leaning.frames, 'squat', thresholds);
    final r = compare(
      a,
      analyse(clean.frames, 'squat', thresholds),
      phaseTrack(leaning, clean, thresholds, 'squat'),
    );
    for (final (label, image) in keyMoments(a, widest: r.widest)) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pump(const Duration(seconds: 2)); // stays there: paused
      expect(find.textContaining('Image ${image + 1} / '), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without a reference: no widest shift, path and speed remain', (
    tester,
  ) async {
    await tester.pumpWidget(screen(reference: false));
    expect(find.text('Écart max'), findsNothing);
    expect(find.text('Point bas'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('speed_curve')),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Pointes : '), findsOneWidget);
    expect(find.textContaining('Épaules : '), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (size, scale) in const [
    (Size(375, 667), 1.0),
    (Size(375, 667), 2.0),
    (Size(667, 375), 1.5),
  ]) {
    testWidgets('analysis at $size, text ×$scale: whole and accessible', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(screen());
      await tester.ensureVisible(find.text('Point bas'));
      await tester.tap(find.text('Point bas'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(
        find.byKey(const Key('speed_curve')),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(
        find.bySemanticsLabel(RegExp('Vitesse de l’angle : ')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      handle.dispose();
    });
  }
}
