/// Surveillance mode (F6, F11): wraps [FallDetector] with what the alert screen needs, namely
/// a countdown before the alert, a "je vais bien" cancellation and the alert reason.
library;

import '../core/model.dart';
import '../core/thresholds.dart';
import '../fall/fall_detector.dart';

class SurveillanceUpdate {
  const SurveillanceUpdate(this.state, this.secondsLeft);

  final FallState state;

  /// Seconds before the alert while the person lies still (counted from the first image of
  /// the confirmation); null outside the confirmation.
  final double? secondsLeft;

  bool get alerting => state == FallState.alert;
}

class SurveillanceController {
  SurveillanceController(this.thresholds)
    : _detector = FallDetector(thresholds);

  final Thresholds thresholds;
  final FallDetector _detector;
  int? _confirmingSince;

  /// One image; [frame] is null when no usable skeleton was found at time [t].
  SurveillanceUpdate process(PoseFrame? frame, int t) {
    final state = frame == null ? _detector.tick(t) : _detector.process(frame);
    if (state == FallState.confirming || state == FallState.impact) {
      _confirmingSince ??= t;
      final waited = (t - _confirmingSince!) / 1e6;
      // Out of sight, the detector waits longer: the countdown must say so, not stop at 0.
      final total =
          thresholds.value('fall', 'confirm_s') +
          (frame == null
              ? thresholds.value('fall', 'lost_skeleton_extra_s')
              : 0);
      return SurveillanceUpdate(
        state,
        (total - waited).clamp(0, total).toDouble(),
      );
    }
    _confirmingSince = null;
    return SurveillanceUpdate(state, null);
  }

  /// The person pressed "je vais bien": the alert is dismissed and detection starts afresh.
  void dismiss() {
    _detector.reset();
    _confirmingSince = null;
  }
}
