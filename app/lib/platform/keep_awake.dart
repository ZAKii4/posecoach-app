import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the screen on during a session (M21). Never throws: without the plugin
/// (tests, desktop) the screen simply may lock.
Future<void> keepAwake(bool on) async {
  try {
    await WakelockPlus.toggle(enable: on);
  } catch (_) {}
}
