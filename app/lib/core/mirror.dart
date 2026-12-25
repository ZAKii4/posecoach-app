/// Front camera: exact left/right reflections of a skeleton.
///
/// The plugin delivers the front camera already mirrored (`isVideoMirrored = true`), to the
/// preview and to the analysis alike. ML Kit then sees a reflected person: x is reversed and
/// what it calls "left" is the person's right. [unmirror] undoes both, so every module works
/// on the skeleton the back camera would have given. [reflectX] only moves the points, to
/// draw that skeleton over the mirrored preview.
library;

import 'model.dart';

/// Index of the same body part on the other side, in BlazePose order (0, the nose: itself).
int oppositeSide(int i) => switch (i) {
  0 => 0,
  >= 1 && <= 3 => i + 3,
  >= 4 && <= 6 => i - 3,
  _ => i.isOdd ? i + 1 : i - 1,
};

/// x -> 1 - x, the same indices: angles and distances do not change.
PoseFrame reflectX(PoseFrame frame) => PoseFrame(
  frame.t,
  [for (final p in frame.landmarks) Landmark(1 - p.x, p.y, p.z, p.v)],
  frame.width,
  frame.height,
  frame.quality,
);

/// The skeleton of a mirrored image as it really is: x -> 1 - x and left/right swapped back.
PoseFrame unmirror(PoseFrame frame) {
  final lms = frame.landmarks;
  return PoseFrame(
    frame.t,
    [
      for (var i = 0; i < lms.length; i++)
        if (lms[oppositeSide(i)] case final p) Landmark(1 - p.x, p.y, p.z, p.v),
    ],
    frame.width,
    frame.height,
    frame.quality,
  );
}
