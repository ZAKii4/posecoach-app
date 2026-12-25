/// Vibrations of a session, all switched off at once by the "Vibrations" setting.
library;

import 'package:flutter/services.dart';

class Haptics {
  const Haptics(this.enabled);

  final bool enabled;

  void heavy() {
    if (enabled) HapticFeedback.heavyImpact();
  }

  void medium() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  void light() {
    if (enabled) HapticFeedback.lightImpact();
  }

  void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }
}
