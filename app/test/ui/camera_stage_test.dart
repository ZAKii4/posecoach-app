// The picture and its skeleton must never be stretched: an angle drawn on a distorted
// canvas is a wrong angle.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/ui/overlay.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/skeleton_painter.dart';
import 'package:posecoach/ui/surveillance_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

/// Same layout as the plugin's CameraPreview: an AspectRatio around the overlay.
class _Camera implements FrameSource {
  final _c = StreamController<PoseSample>.broadcast();
  @override
  Stream<PoseSample> get samples => _c.stream;
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async => _c.close();
  @override
  Widget preview(Widget skeleton) =>
      AspectRatio(aspectRatio: 480 / 640, child: skeleton);
}

Finder get _canvas => find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is SkeletonPainter,
);

void main() {
  final screens = <String, Widget Function(FrameSource)>{
    'session': (s) => SessionScreen(
      thresholds: thresholds,
      exercise: 'squat',
      view: 'profil',
      source: s,
    ),
    'surveillance': (s) =>
        SurveillanceScreen(thresholds: thresholds, source: s),
  };
  for (final entry in screens.entries) {
    testWidgets('${entry.key}: a 480x640 picture keeps its proportions', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: Studio.theme(), home: entry.value(_Camera())),
      );
      await tester.pump();
      final size = tester.getSize(_canvas);
      expect(size.width / size.height, closeTo(480 / 640, 1e-3));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }

  test(
    'the angle written on the arc is the image angle, whatever the canvas',
    () {
      // A right angle at the left knee, in pixels of a 480x640 image.
      final lms = List.filled(33, const Landmark(0, 0, 0, 0));
      lms[23] = const Landmark(140 / 480, 300 / 640, 0, 1);
      lms[25] = const Landmark(240 / 480, 400 / 640, 0, 1);
      lms[27] = const Landmark(140 / 480, 500 / 640, 0, 1);
      final frame = PoseFrame(0, lms, 480, 640);
      for (final canvas in const [(480.0, 640.0), (390.0, 844.0), (1.0, 1.0)]) {
        final arc = jointArc(frame, 'squat', 0.5, 0.3, canvas.$1, canvas.$2)!;
        expect(arc.degrees, closeTo(90, 1e-6), reason: '$canvas');
      }
    },
  );
}
