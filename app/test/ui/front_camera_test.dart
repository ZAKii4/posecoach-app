// Front camera (mirror), camera errors, orientation: the skeleton stays the real one, only
// the drawing is reflected.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart' show CameraException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/camera_problem.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/coaching/demo.dart';
import 'package:posecoach/core/features.dart';
import 'package:posecoach/core/mirror.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/recording.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/session/settings.dart';
import 'package:posecoach/ui/augmented_painter.dart';
import 'package:posecoach/ui/camera_screen.dart';
import 'package:posecoach/ui/orientation_scope.dart';
import 'package:posecoach/ui/overlay.dart' show PlacementPhase;
import 'package:posecoach/ui/performance_test_screen.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/skeleton_painter.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

/// 33 different points, so that any mix-up shows.
final real = PoseFrame(
  7,
  [for (var i = 0; i < 33; i++) Landmark(0.1 + i / 50, i / 40, -i / 9, i / 33)],
  480,
  640,
);

/// What ML Kit answers on the mirrored buffer: x reversed, sides exchanged.
PoseFrame seenInMirror(PoseFrame f) => PoseFrame(
  f.t,
  [
    for (var i = 0; i < 33; i++)
      if (f.landmarks[oppositeSide(i)] case final p)
        Landmark(1 - p.x, p.y, p.z, p.v),
  ],
  f.width,
  f.height,
);

class FakeCamera implements LiveCamera {
  FakeCamera({this.startError, this.switchError});
  Object? startError;
  final Object? switchError;
  int starts = 0, restarts = 0;
  final landscape = <bool>[];
  final c = StreamController<PoseSample>.broadcast();
  @override
  bool mirrored = false;
  @override
  Stream<PoseSample> get samples => c.stream;
  @override
  Future<void> start() async {
    starts++;
    if (startError case final e?) throw e;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> switchLens() async {
    if (switchError case final e?) throw e;
    mirrored = !mirrored;
  }

  @override
  Future<void> restart() async => restarts++;
  @override
  Future<void> setLandscape(bool value) async => landscape.add(value);
  @override
  Widget preview(Widget skeleton) =>
      AspectRatio(aspectRatio: 3 / 4, child: skeleton);
}

Future<void> leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  test('sides are exchanged by pairs, the nose stays', () {
    expect(oppositeSide(0), 0);
    expect(oppositeSide(1), 4);
    expect(oppositeSide(6), 3);
    expect(oppositeSide(11), 12);
    expect(oppositeSide(28), 27);
    for (var i = 0; i < 33; i++) {
      expect(oppositeSide(oppositeSide(i)), i);
    }
  });

  test('unmirror gives back exactly the real skeleton', () {
    final back = unmirror(seenInMirror(real));
    for (var i = 0; i < 33; i++) {
      final a = back.landmarks[i], b = real.landmarks[i];
      expect(a.x, closeTo(b.x, 1e-12), reason: 'x$i');
      expect((a.y, a.z, a.v), (b.y, b.z, b.v), reason: '$i');
    }
    expect((back.t, back.width, back.height), (7, 480, 640));
  });

  test('every angle is the one the back camera would give', () {
    final frames = demoFrames('squat', thresholds);
    final direct = FeatureExtractor(thresholds.visibilityMin);
    final front = FeatureExtractor(thresholds.visibilityMin);
    for (final f in frames) {
      final a = direct.process(f).angles;
      final b = front.process(unmirror(seenInMirror(f))).angles;
      for (final name in a.keys) {
        if (a[name] == null) {
          expect(b[name], isNull);
        } else {
          expect(b[name], closeTo(a[name]!, 1e-9), reason: '$name ${f.t}');
        }
      }
    }
  });

  test('images stay upright: portrait, or the side held by the phone', () {
    const o = DeviceOrientation.landscapeRight;
    expect(captureOrientation(false, o), DeviceOrientation.portraitUp);
    expect(captureOrientation(true, o), o);
    expect(captureOrientation(true, DeviceOrientation.portraitUp, o), o);
    expect(
      captureOrientation(true, DeviceOrientation.portraitUp),
      DeviceOrientation.landscapeLeft,
    );
  });

  test('the lens is written in the context of a take, and checked', () {
    RecordingContext context(String? lens) => RecordingContext(
      subject: 's01',
      exercise: 'squat',
      view: 'profil',
      source: 'mlkit',
      device: 'iPhone',
      consent: true,
      cameraLens: lens,
    );
    final frames = demoFrames('squat', thresholds).take(3).toList();
    final json = jsonDecode(encodeRecording(frames, context('front')).json);
    expect(json['camera_lens'], 'front');
    expect(
      jsonDecode(encodeRecording(frames, context(null)).json),
      isNot(contains('camera_lens')),
    );
    expect(() => encodeRecording(frames, context('side')), throwsArgumentError);
  });

  test('the camera choice survives a save; absent before: back camera', () {
    expect(AppSettings.fromJson(const {}).frontCamera, isFalse);
    final s = const AppSettings().copyWith(frontCamera: true);
    expect(AppSettings.fromJson(s.toJson()).frontCamera, isTrue);
  });

  test('camera errors are said in words, never as a raw exception', () {
    final denied = cameraProblem(CameraException('CameraAccessDenied', 'x'));
    expect(denied.openSettings, isTrue);
    expect(denied.title, 'Caméra non autorisée');
    for (final code in ['noFrontCamera', 'whatever']) {
      final p = cameraProblem(CameraException(code, 'raw words'));
      expect(p.openSettings, isFalse);
      expect('${p.title}${p.advice}', isNot(contains('raw words')));
    }
    expect(cameraProblem(StateError('x')).title, contains('ne répond pas'));
  });

  Widget session(FrameSource s) => SessionScreen(
    thresholds: thresholds,
    exercise: 'squat',
    view: 'profil',
    source: s,
  );
  final screens = <String, Widget Function(FrameSource)>{
    'session': session,
    'surveillance': (s) =>
        SurveillanceScreen(thresholds: thresholds, source: s),
    'chair stand': (s) => PerformanceTestScreen(
      test: PerformanceTest.chairStand,
      thresholds: thresholds,
      source: s,
    ),
  };

  for (final entry in screens.entries) {
    testWidgets('${entry.key}: flipping the camera reflects the drawing', (
      tester,
    ) async {
      final camera = FakeCamera();
      await tester.pumpWidget(
        MaterialApp(theme: Studio.theme(), home: entry.value(camera)),
      );
      await tester.pump();
      SkeletonPainter painter() =>
          tester
                  .widgetList<CustomPaint>(find.byType(CustomPaint))
                  .firstWhere((p) => p.painter is SkeletonPainter)
                  .painter!
              as SkeletonPainter;
      expect(painter().mirror, isFalse);
      await tester.tap(find.byTooltip('Passer à la caméra avant (miroir)'));
      await tester.pump();
      expect(painter().mirror, isTrue);
      expect(find.byTooltip('Passer à la caméra arrière'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('${entry.key}: a refused camera explains and offers Réglages', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: Studio.theme(),
          home: entry.value(
            FakeCamera(startError: CameraException('CameraAccessDenied', '')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ouvrir Réglages'), findsOneWidget);
      expect(find.text('Caméra non autorisée'), findsWidgets);
      // Nothing drawn over the explanation.
      expect(find.text('0:00'), findsNothing);
      expect(find.textContaining('CameraException'), findsNothing);
      expect(tester.takeException(), isNull);
      await leave(tester);
    });
  }

  testWidgets('a busy camera can be tried again', (tester) async {
    final camera = FakeCamera(startError: CameraException('busy', ''));
    await tester.pumpWidget(
      MaterialApp(theme: Studio.theme(), home: session(camera)),
    );
    await tester.pump();
    camera.startError = null;
    await tester.tap(find.text('Réessayer'));
    await tester.pump();
    expect(camera.starts, 2);
    expect(find.byType(CameraIssuePanel), findsNothing);
    await leave(tester);
  });

  testWidgets('no flip button on a replay, nor once the set has started', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: session(ReplaySource(const [], speed: 1000)),
      ),
    );
    expect(find.byIcon(Icons.flip_camera_ios_rounded), findsNothing);
    await leave(tester);

    final camera = FakeCamera();
    await tester.pumpWidget(
      MaterialApp(theme: Studio.theme(), home: session(camera)),
    );
    expect(find.byIcon(Icons.flip_camera_ios_rounded), findsOneWidget);
    final standing = demoFrames('squat', thresholds).first;
    for (var t = 0; t <= 6000000; t += 200000) {
      camera.c.add(
        PoseSample(
          t: t,
          frame: PoseFrame(t, standing.landmarks, 480, 640),
          inferenceMicros: 0,
          width: 480,
          height: 640,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.byIcon(Icons.flip_camera_ios_rounded), findsNothing);
    await leave(tester);
  });

  testWidgets('the camera follows the screen in landscape', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 932);
    final camera = FakeCamera();
    await tester.pumpWidget(
      MaterialApp(
        home: SurveillanceScreen(thresholds: thresholds, source: camera),
      ),
    );
    tester.view.physicalSize = const Size(932, 430);
    await tester.pump();
    expect(camera.landscape, [false, true]);
    await leave(tester);
  });

  testWidgets('orientation: free, then locked, then portrait again', (
    tester,
  ) async {
    final asked = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          asked.add((call.arguments as List).length);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final first = OrientationScope();
    first.lock(landscape: true);
    final next = OrientationScope(); // the next page opens first…
    first.release(); // …then the previous one is disposed
    next.release();
    expect(asked, [3, 2, 3, 3, 1]);
  });

  test('augmented layer: repaints when the mirror changes', () {
    AugmentedPainter p(bool mirror) => AugmentedPainter(
      thresholds: thresholds,
      exercise: 'squat',
      update: null,
      placement: PlacementPhase.searching,
      mirror: mirror,
    );
    expect(p(true).shouldRepaint(p(false)), isTrue);
    expect(p(true).shouldRepaint(p(true)), isFalse);
  });
}
