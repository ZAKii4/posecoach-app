import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:posecoach/camera/pose_converter.dart';

Pose pose() => Pose(
  landmarks: {
    for (final type in PoseLandmarkType.values)
      type: PoseLandmark(
        type: type,
        x: type.index.toDouble(),
        y: 320,
        z: -48,
        likelihood: 0.9,
      ),
  },
);

void main() {
  test('ML Kit types sit at the BlazePose indices used by the modules', () {
    expect(PoseLandmarkType.values.length, 33);
    expect(
      {
        for (final type in [
          PoseLandmarkType.leftShoulder,
          PoseLandmarkType.rightShoulder,
          PoseLandmarkType.leftElbow,
          PoseLandmarkType.rightElbow,
          PoseLandmarkType.leftWrist,
          PoseLandmarkType.rightWrist,
          PoseLandmarkType.leftHip,
          PoseLandmarkType.rightHip,
          PoseLandmarkType.leftKnee,
          PoseLandmarkType.rightKnee,
          PoseLandmarkType.leftAnkle,
          PoseLandmarkType.rightAnkle,
        ])
          type.index,
      },
      {11, 12, 13, 14, 15, 16, 23, 24, 25, 26, 27, 28},
    );
  });

  test('pixels are normalized by width and height, z like x', () {
    final frame = poseFrameFromPose(pose(), t: 5, width: 480, height: 640)!;
    final hip = frame.landmarks[23];
    expect(frame.t, 5);
    expect((frame.width, frame.height), (480, 640));
    expect(hip.x, closeTo(23 / 480, 1e-12));
    expect(hip.y, 0.5);
    expect(hip.z, closeTo(-0.1, 1e-12));
    expect(hip.v, 0.9);
  });

  test('points outside the image are not clipped', () {
    final outside = pose();
    outside.landmarks[PoseLandmarkType.nose] = PoseLandmark(
      type: PoseLandmarkType.nose,
      x: -48,
      y: 704,
      z: 0,
      likelihood: 0.1,
    );
    final nose = poseFrameFromPose(
      outside,
      t: 0,
      width: 480,
      height: 640,
    )!.landmarks[0];
    expect(nose.x, closeTo(-0.1, 1e-12));
    expect(nose.y, closeTo(1.1, 1e-12));
  });

  test('an incomplete pose gives no frame rather than invented points', () {
    final incomplete = pose()..landmarks.remove(PoseLandmarkType.leftKnee);
    expect(
      poseFrameFromPose(incomplete, t: 0, width: 480, height: 640),
      isNull,
    );
  });
}
