import 'package:flutter_tts/flutter_tts.dart';

/// Speaks short coaching sentences. Offline: uses the iOS system voice.
abstract class Voice {
  Future<void> speak(String sentence);
  Future<void> stop();
}

/// Does nothing: default in tests and when the user turns the voice off.
class SilentVoice implements Voice {
  const SilentVoice();

  @override
  Future<void> speak(String sentence) async {}

  @override
  Future<void> stop() async {}
}

class SystemVoice implements Voice {
  SystemVoice({this.rate = 0.5});

  /// iOS speech rate (0.5 is the system's normal pace), from the settings.
  final double rate;
  FlutterTts? _tts;

  Future<FlutterTts> _ready() async {
    final existing = _tts;
    if (existing != null) return existing;
    final tts = FlutterTts();
    await tts.setLanguage('fr-FR');
    await tts.setSpeechRate(rate);
    return _tts = tts;
  }

  @override
  Future<void> speak(String sentence) async {
    try {
      final tts = await _ready();
      await tts.stop();
      await tts.speak(sentence);
    } catch (_) {
      // A missing voice must never break the session.
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
