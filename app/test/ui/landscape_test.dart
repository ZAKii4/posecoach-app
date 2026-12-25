// Landscape: picture beside a panel readable at 3 m, nothing cut, nothing lost on rotation.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/circuit.dart';
import 'package:posecoach/session/emergency_contact.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/ui/circuit_screen.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/skeleton_painter.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/theme.dart';
import 'package:posecoach/ui/wide_layout.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Source implements FrameSource {
  final c = StreamController<PoseSample>.broadcast();
  @override
  Stream<PoseSample> get samples => c.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Widget preview(Widget skeleton) =>
      AspectRatio(aspectRatio: 4 / 3, child: skeleton);

  void send(PoseFrame f, int t) => c.add(
    PoseSample(
      t: t,
      frame: PoseFrame(t, f.landmarks, 480, 640),
      inferenceMicros: 0,
      width: 480,
      height: 640,
    ),
  );
}

void size(WidgetTester tester, double w, double h, {double text = 1}) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

final skeleton = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is SkeletonPainter,
);

void main() {
  test('panel width: 40 %, within what stays readable', () {
    expect(sidePanelWidth(932), closeTo(372.8, 1e-9));
    expect(sidePanelWidth(600), 260);
    expect(sidePanelWidth(1200), 400);
  });

  for (final (w, h) in const [(667.0, 375.0), (932.0, 430.0)]) {
    testWidgets('session ${w.round()}×${h.round()}: count, cue, actions beside '
        'the picture, 4:3 kept', (tester) async {
      size(tester, w, h);
      final source = _Source();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SessionScreen(
            thresholds: thresholds,
            exercise: 'squat',
            view: 'profil',
            source: source,
            plan: const WorkoutPlan(targetReps: 5, sets: 3, restS: 30),
          ),
        ),
      );
      final frames = demoFrames('squat', thresholds);
      // Standing until the countdown ends, then one squat.
      for (var t = 0; t < 6000000; t += 200000) {
        source.send(frames.first, t);
        await tester.pump(const Duration(milliseconds: 1));
      }
      for (final f in frames) {
        source.send(f, 6000000 + f.t);
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(tester.takeException(), isNull);
      final picture = tester.getRect(skeleton.first);
      expect(picture.width / picture.height, closeTo(4 / 3, 1e-3));
      expect(picture.height, greaterThan(h * 0.6));
      // Read from 3 m: the count fills half of the panel. The width is measured, not the
      // height, because the letters of the test font are square.
      expect(
        tester.getRect(find.textContaining(' / 5')).width,
        greaterThan(sidePanelWidth(w) * 0.45),
      );
      final screen = Offset.zero & Size(w, h);
      final counter = find.textContaining(' / 5');
      for (final f in [counter, find.text('Terminer'), find.text('Pause')]) {
        final r = tester.getRect(f);
        expect(screen.contains(r.topLeft), isTrue, reason: '$f $r');
        expect(screen.contains(r.bottomRight), isTrue, reason: '$f $r');
        expect(r.overlaps(picture), isFalse, reason: '$f covers the picture');
      }
      await leave(tester);
    });
  }

  testWidgets('the alert in landscape: "Je vais bien" whole and large', (
    tester,
  ) async {
    for (final text in [1.0, 2.0]) {
      size(tester, 667, 375, text: text);
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SurveillanceScreen(
            thresholds: thresholds,
            source: _Source(),
            contacts: MemoryContactStore(),
          ),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(find.text('Tester l’alerte'));
      await tester.tap(find.text('Tester l’alerte'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.byType(FilledButton));
      expect(button.height, greaterThanOrEqualTo(96));
      expect(button.bottom, lessThanOrEqualTo(375));
      await tester.tap(find.text('Je vais bien'));
      await tester.pump();
      expect(find.text('Je vais bien'), findsNothing);
      await leave(tester);
    }
  });

  testWidgets(
    'turning the phone in a circuit keeps the camera and the session',
    (tester) async {
      size(tester, 375, 667);
      var opened = 0;
      final source = _Source();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: CircuitScreen(
            circuit: Circuit.all(thresholds).first,
            thresholds: thresholds,
            source: () {
              opened++;
              return source;
            },
          ),
        ),
      );
      for (var i = 0; i < 20 && opened == 0; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(opened, 1);
      final before = tester.state(find.byType(SessionScreen));
      tester.view.physicalSize = const Size(667, 375);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(opened, 1);
      expect(tester.state(find.byType(SessionScreen)), same(before));
      expect(find.byType(AppBar), findsNothing);
      await leave(tester);
    },
  );
}
