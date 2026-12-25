// E6: the explanation screen, and an alert that nothing can hide.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/fall/fall_detector.dart';
import 'package:posecoach/fall/fall_scenes.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/surveillance_log.dart';
import 'package:posecoach/ui/fall_lab_screen.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/theme.dart';

import 'front_camera_test.dart' show FakeCamera;

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

class _Voice implements Voice {
  _Voice(this.said);
  final List<String> said;
  @override
  Future<void> speak(String sentence) async => said.add(sentence);
  @override
  Future<void> stop() async {}
}

class _Source implements FrameSource {
  final c = StreamController<PoseSample>.broadcast();
  @override
  Stream<PoseSample> get samples => c.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Widget preview(Widget skeleton) => skeleton;
}

void main() {
  test('each state is explained with its own numbers', () {
    final fall = playScene(FallScene.all[2], thresholds);
    String first(FallState s) =>
        explainStep(fall.firstWhere((e) => e.state == s), thresholds);
    expect(first(FallState.normal), contains('moins de 1,2'));
    expect(first(FallState.impact), contains('impact possible'));
    expect(first(FallState.confirming), contains('0,0 s sur 5,0 s'));
    expect(first(FallState.alert), contains('l’alerte part'));
    final bed = playScene(FallScene.all[1], thresholds).last;
    expect(explainStep(bed, thresholds), contains('sans impact avant'));
  });

  testWidgets('a fall plays to the alert, stops, and can be scrubbed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: FallLabScreen(thresholds: thresholds),
      ),
    );
    await tester.tap(find.text('Chute sans se relever'));
    final steps = playScene(FallScene.all[2], thresholds).length;
    for (var i = 0; i < steps + 5; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(find.textContaining('l’alerte part'), findsOneWidget);
    expect(find.byTooltip('Lecture'), findsOneWidget); // finished by itself
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(0);
    await tester.pump();
    expect(find.textContaining('rien à signaler'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('back from another app: said, logged, camera opened again', (
    tester,
  ) async {
    var clock = DateTime(2026, 12, 24, 10);
    final camera = FakeCamera();
    final said = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SurveillanceScreen(
          thresholds: thresholds,
          source: camera,
          voice: _Voice(said),
          now: () => clock,
        ),
      ),
    );
    void go(AppLifecycleState s) =>
        tester.binding.handleAppLifecycleStateChanged(s);
    // The control centre only: the camera goes on, nothing to say.
    go(AppLifecycleState.inactive);
    go(AppLifecycleState.resumed);
    await tester.pump();
    expect(camera.restarts, 0);

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      go(s);
    }
    clock = clock.add(const Duration(minutes: 3, seconds: 20));
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      go(s);
    }
    await tester.pump();
    expect(camera.restarts, 1);
    expect(find.textContaining('Interrompue pendant 3 min'), findsOneWidget);
    expect(said.single, contains('3 min d’interruption'));
    await tester.ensureVisible(find.textContaining('Journal ('));
    await tester.tap(find.textContaining('Journal ('));
    await tester.pumpAndSettle();
    expect(find.text('Surveillance interrompue'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('how long nobody was watching, in words', () {
    expect(gapText(const Duration(seconds: 45)), '45 s');
    expect(gapText(const Duration(seconds: 200)), '3 min');
    expect(gapText(const Duration(minutes: 125)), '2 h 05');
  });

  for (final over in ['the log', 'the explanations']) {
    testWidgets('a real alert closes $over: "Je vais bien" can be touched', (
      tester,
    ) async {
      final source = _Source();
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: SurveillanceScreen(thresholds: thresholds, source: source),
        ),
      );
      if (over == 'the log') {
        await tester.ensureVisible(find.textContaining('Journal ('));
        await tester.tap(find.textContaining('Journal ('));
      } else {
        await tester.tap(find.byTooltip('Comprendre la détection'));
      }
      await tester.pump(const Duration(milliseconds: 500));
      for (final f in FallScene.all[2].frames()) {
        source.c.add(
          PoseSample(
            t: f.t,
            frame: f,
            inferenceMicros: 0,
            width: f.width,
            height: f.height,
          ),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Chute détectée'), findsOneWidget);
      await tester.tap(find.text('Je vais bien'), warnIfMissed: true);
      await tester.pump();
      expect(find.text('Chute détectée'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
