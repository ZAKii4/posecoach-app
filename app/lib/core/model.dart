/// Shared types (design document, section 4). Python mirror: `lab/posecoach/core.py`.
library;

/// Number of keypoints, in BlazePose order.
const landmarkCount = 33;

class Landmark {
  const Landmark(this.x, this.y, this.z, this.v);

  /// x, y are fractions of the image width and height (y downwards), z is relative depth
  /// scaled like x, v is the confidence in [0, 1].
  final double x, y, z, v;
}

class FrameQuality {
  const FrameQuality(
    this.brightness,
    this.sharpness,
    this.framingOk, [
    this.subjectRatio,
  ]);

  final double brightness, sharpness;
  final bool framingOk;

  /// Mean gray inside the body box over the mean outside (backlight cue); null if unknown.
  final double? subjectRatio;
}

class PoseFrame {
  const PoseFrame(
    this.t,
    this.landmarks,
    this.width,
    this.height, [
    this.quality,
  ]);

  /// Microseconds since the start of the session.
  final int t;
  final List<Landmark> landmarks;
  final int width, height;
  final FrameQuality? quality;
}

enum Exercise { squat, dips, jumpSquat, rest }
