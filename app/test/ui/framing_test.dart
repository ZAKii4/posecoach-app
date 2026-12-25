// M10: the placement follows the exercise and the view, and names what is out of the image.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:posecoach/camera/pose_camera.dart';
import 'package:posecoach/core/image_quality.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/platform/voice.dart';
import 'package:posecoach/session/frame_source.dart';
import 'package:posecoach/ui/overlay.dart';
import 'package:posecoach/ui/session_screen.dart';
import 'package:posecoach/ui/theme.dart';

final thresholds = Thresholds.parse(
  File('assets/thresholds.json').readAsStringSync(),
);

/// Standing, centred; [far]: visibility of the right side; [ankleY]: where the feet are.
PoseFrame person(int t, {double far = 0.9, double ankleY = 0.9}) => PoseFrame(
  t,
  [
    for (var i = 0; i < 33; i++)
      if ({11: 0.2, 13: 0.35, 15: 0.45, 23: 0.5, 25: 0.7, 27: ankleY}[i.isOdd
              ? i
              : i - 1]
          case final y? when i >= 11)
        Landmark(0.5, y, 0, i.isOdd ? 0.9 : far)
      else
        const Landmark(0.5, 0.15, 0, 0.9),
  ],
  480,
  640,
);

class _Voice implements Voice {
  final said = <String>[];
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
  test(
    'a pure profile starts the countdown although the far side is hidden',
    () {
      final guide = PlacementGuide(thresholds);
      PlacementPhase at(int t) {
        final f = person(t, far: 0.1);
        return guide.update(
          f,
          t,
          framing: framingFor(f.landmarks, 'squat', 'profil', thresholds),
        );
      }

      expect(at(0), PlacementPhase.placed);
      expect(at(1100000), PlacementPhase.countdown);
      // Before M10 the same images never left "searching".
      expect(
        PlacementGuide(thresholds).update(person(0, far: 0.1), 0),
        PlacementPhase.searching,
      );
    },
  );

  test('missing edges: feet at the bottom, shoulders on top, sides', () {
    expect(missingEdges(null), isEmpty);
    expect(missingEdges(const Framing(['ankle'], false)), {FrameEdge.bottom});
    expect(missingEdges(const Framing(['shoulder', 'knee'], false)), {
      FrameEdge.top,
      FrameEdge.bottom,
    });
    expect(missingEdges(const Framing(['wrist'], false)), isEmpty);
    expect(missingEdges(const Framing(['hip'], true)), {
      FrameEdge.left,
      FrameEdge.right,
    });
  });

  test('the advice is said after holding, then not too often', () {
    final voice = FramingVoice(thresholds);
    final s = (thresholds.value('overlay', 'framing_voice_s') * 1e6).round();
    expect(voice.update('A', 0), isNull);
    expect(voice.update('A', s - 1), isNull);
    expect(voice.update('A', s), 'A');
    expect(voice.update('A', 2 * s), isNull);
    expect(voice.update('A', 3 * s), 'A');
    expect(voice.update('B', 3 * s + 1), isNull); // another advice starts over
    expect(voice.update(null, 9 * s), isNull);
  });

  testWidgets('feet out of the image: written, then said', (tester) async {
    final source = _Source(), voice = _Voice();
    await tester.pumpWidget(
      MaterialApp(
        theme: Studio.theme(),
        home: SessionScreen(
          thresholds: thresholds,
          exercise: 'squat',
          view: 'profil',
          source: source,
          voice: voice,
        ),
      ),
    );
    for (var t = 0; t <= 5000000; t += 100000) {
      source.c.add(
        PoseSample(
          t: t,
          frame: person(t, ankleY: 1.1),
          inferenceMicros: 0,
          width: 480,
          height: 640,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(find.text('Reculez : pieds hors champ.'), findsOneWidget);
    expect(voice.said, ['Reculez : pieds hors champ.']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
