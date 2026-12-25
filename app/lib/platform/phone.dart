/// Lot 3, F11: opening a phone call. iOS always asks the user to confirm a `tel:` call,
/// so PoseCoach never calls by itself.
library;

import 'package:url_launcher/url_launcher.dart';

abstract class Dialer {
  /// Opens the call screen for [number]; false when the phone refused.
  Future<bool> call(String number);
}

/// Opens the page of PoseCoach in the iOS settings (camera permission); false if refused.
Future<bool> openPhoneSettings() async {
  try {
    return await launchUrl(Uri.parse('app-settings:'));
  } on Object {
    return false;
  }
}

class SystemDialer implements Dialer {
  const SystemDialer();

  @override
  Future<bool> call(String number) async {
    try {
      return await launchUrl(Uri(scheme: 'tel', path: number));
    } on Object {
      return false; // never throw from an alert screen
    }
  }
}

/// Remembers the calls instead of making them (tests, replays).
class RecordingDialer implements Dialer {
  final calls = <String>[];

  @override
  Future<bool> call(String number) async {
    calls.add(number);
    return true;
  }
}
