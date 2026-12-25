// The scale (longest torso, in pixels) must come from the place where the exercise is done,
// not from the moment the phone was put down one metre from the camera.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/ui/session_panels.dart';
import 'package:posecoach/ui/session_screen.dart';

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
  Widget preview(Widget skeleton) => skeleton;
}

PoseFrame at(PoseFrame f, int t, double zoom) => PoseFrame(
  t,
  [
    for (final p in f.landmarks)
      Landmark(0.5 + (p.x - 0.5) * zoom, 0.5 + (p.y - 0.5) * zoom, p.z, p.v),
  ],
  f.width,
  f.height,
);

/// Height announced for a jump done after [nearZoom] (1: always at the same distance).
Future<String> jump(WidgetTester tester, double nearZoom) async {
  final source = _Source();
  await tester.pumpWidget(
    MaterialApp(
      home: SessionScreen(
        key: UniqueKey(),
        thresholds: thresholds,
        exercise: 'jump_squat',
        view: 'profil',
        source: source,
      ),
    ),
  );
  final frames = demoFrames('jump_squat', thresholds);
  final heights = <String>[];
  var t = 0;
  Future<void> send(PoseFrame f, double zoom) async {
    source.c.add(
      PoseSample(
        t: t,
        frame: at(f, t, zoom),
        inferenceMicros: 0,
        width: f.width,
        height: f.height,
      ),
    );
    t += 40000;
    await tester.pump(const Duration(milliseconds: 1));
    final said = find.textContaining(RegExp(r'\d+ cm'));
    if (said.evaluate().isNotEmpty) {
      heights.add(
        RegExp(r'(\d+) cm')
            .firstMatch(tester.widget<Text>(said.first).data!)![1]!,
      );
    }
  }

  for (var i = 0; i < 25; i++) {
    await send(frames.first, nearZoom); // putting the phone down
  }
  for (var i = 0; i < 50; i++) {
    await send(
      frames.first,
      nearZoom + (1 - nearZoom) * i / 50,
    ); // stepping back
  }
  for (var i = 0; i < 150; i++) {
    await send(frames.first, 1); // placed: countdown, then go
  }
  for (final f in frames) {
    await send(f, 1);
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
  return heights.isEmpty ? 'none' : heights.first;
}

void main() {
  testWidgets('a jump is measured the same after coming close to the phone', (
    tester,
  ) async {
    final expected = await jump(tester, 1);
    expect(expected, isNot('none'));
    expect(await jump(tester, 1.8), expected);
  });

  testWidgets('a cue that changes and comes back at once does not break', (
    tester,
  ) async {
    Future<void> show(String cue) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CueCard(cue: cue, good: true)),
      ),
    );
    for (final cue in ['A', 'B', 'A', 'B', 'A']) {
      await show(cue);
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    expect(find.text('A'), findsOneWidget);
  });

  testWidgets('a short cue starts on the left, like a long one', (
    tester,
  ) async {
    double? left;
    for (final cue in ['Go', 'Placez-vous']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CueCard(cue: cue, good: true)),
        ),
      );
      await tester.pumpAndSettle();
      left ??= tester.getTopLeft(find.text(cue)).dx;
      expect(tester.getTopLeft(find.text(cue)).dx, left);
    }
  });
}
