import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../core/model.dart';

/// Converts an ML Kit pose (pixels of the analyzed buffer) into a [PoseFrame].
///
/// `PoseLandmarkType.index` follows the BlazePose order. On iOS the plugin ignores the
/// rotation metadata, so [width] and [height] must be those of the buffer given to ML Kit.
/// Returns null if a landmark is missing: no point is ever invented.
PoseFrame? poseFrameFromPose(
  Pose pose, {
  required int t,
  required int width,
  required int height,
}) {
  final landmarks = <Landmark>[];
  for (final type in PoseLandmarkType.values) {
    final point = pose.landmarks[type];
    if (point == null) return null;
    landmarks.add(
      Landmark(
        point.x / width,
        point.y / height,
        point.z / width,
        point.likelihood,
      ),
    );
  }
  return PoseFrame(t, landmarks, width, height);
}
