import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/ui/skeleton_painter.dart';

List<Landmark> landmarks({Set<int> hidden = const {}}) => List.generate(
  33,
  (i) => Landmark(0.5, 0.25, 0, hidden.contains(i) ? 0.4 : 0.9),
);

void main() {
  test('normalized points map onto the preview area', () {
    expect(
      toCanvas(const Landmark(0.5, 0.25, 0, 1), const Size(300, 400)),
      const Offset(150, 100),
    );
  });

  test('bones with a hidden end are not drawn', () {
    final all = visibleBones(landmarks(), 0.5);
    expect(all, skeletonBones);
    final withoutKnee = visibleBones(landmarks(hidden: {25}), 0.5);
    expect(withoutKnee.length, all.length - 2);
    expect(withoutKnee.any((bone) => bone.$1 == 25 || bone.$2 == 25), isFalse);
  });

  test('BlazePose sides: odd left, even right, cross bones none', () {
    expect(boneSide((23, 25)), BodySide.left);
    expect(boneSide((24, 26)), BodySide.right);
    expect(boneSide((11, 12)), isNull);
    expect(boneSide((11, 23)), BodySide.left);
  });

  test('near side: the better-seen limb chain; none when equal', () {
    expect(nearSide(landmarks()), isNull);
    expect(nearSide(landmarks(hidden: {24, 26, 28})), BodySide.left);
    expect(nearSide(landmarks(hidden: {11, 25})), BodySide.right);
  });

  test('a tapered bone is wider at its proximal joint', () {
    final q = taperQuad(Offset.zero, const Offset(0, 100), 10, 6);
    expect((q[0] - q[3]).distance, closeTo(10, 1e-9));
    expect((q[1] - q[2]).distance, closeTo(6, 1e-9));
    expect(taperQuad(Offset.zero, Offset.zero, 10, 6).length, 4);
  });

  test('comet trail grows thicker and more opaque toward now', () {
    final s = cometStyle(6);
    expect(s.length, 5);
    for (var i = 1; i < s.length; i++) {
      expect(s[i].width, greaterThan(s[i - 1].width));
      expect(s[i].alpha, greaterThan(s[i - 1].alpha));
    }
    expect(s.last.alpha, closeTo(1, 1e-12));
    expect(cometStyle(1), isEmpty);
  });

  test('bone width follows the torso size, within bounds', () {
    final body = List.generate(33, (_) => const Landmark(0.5, 0.5, 0, 1));
    body[11] = body[12] = const Landmark(0.5, 0.3, 0, 1);
    body[23] = body[24] = const Landmark(0.5, 0.6, 0, 1);
    expect(boneWidth(body, const Size(400, 400)), closeTo(6, 1e-9));
    expect(boneWidth(body, const Size(40, 40)), 3);
  });

  test('paints a full frame with ghost, trail, highlight and flash', () {
    final recorder = ui.PictureRecorder();
    final frame = PoseFrame(0, landmarks(hidden: {24}), 1000, 1000);
    SkeletonPainter(
      frame,
      0.5,
      ghost: List.generate(33, (i) => (0.4, 0.2 + i / 100)),
      trail: [(0.1, 0.1), (0.2, 0.15), (0.3, 0.2)],
      highlight: (25, const Color(0xFF00E676)),
      flash: 0.4,
    ).paint(Canvas(recorder), const Size(300, 400));
    expect(recorder.endRecording(), isNotNull);
    final a = SkeletonPainter(frame, 0.5, flash: 0.2);
    expect(a.shouldRepaint(SkeletonPainter(frame, 0.5, flash: 0.3)), isTrue);
    expect(a.shouldRepaint(SkeletonPainter(frame, 0.5, flash: 0.2)), isFalse);
  });
}
