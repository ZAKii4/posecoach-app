/// B2: a voice coach that says the most important thing, once, at the right moment.
///
/// Cues have a priority (safety > critical posture > depth > tempo/fatigue > encouragement)
/// and a cooldown per kind (`voice_coach.cooldown_s`). A cue waits at most `max_wait_s` for
/// the voice to be free, then is dropped (stale advice is worse than none). While a sentence is
/// being spoken (duration estimated at `chars_per_s`), only a cue of higher priority may
/// interrupt it. Each kind has its own haptic pattern, so the user feels the kind of message
/// without listening.
library;

import '../core/thresholds.dart';
import '../session/session_controller.dart';

enum CueKind { safety, posture, depth, tempo, encouragement }

enum Haptic { double, heavy, medium, light }

const cueHaptics = {
  CueKind.safety: Haptic.double,
  CueKind.posture: Haptic.heavy,
  CueKind.depth: Haptic.medium,
  CueKind.tempo: Haptic.light,
  CueKind.encouragement: Haptic.light,
};

class Cue {
  const Cue(this.kind, this.text);
  final CueKind kind;
  final String text;
  Haptic get haptic => cueHaptics[kind]!;

  @override
  String toString() => '${kind.name}: $text';
}

/// Error codes by kind: risk of injury first, then form, then range of motion.
const _codeKinds = {
  'knees_in': CueKind.safety,
  'landing_stiff': CueKind.safety,
  'trunk': CueKind.posture,
  'rom_top': CueKind.posture,
  'depth': CueKind.depth,
  'rom_bottom': CueKind.depth,
};

const _phrases = {
  'knees_in': 'Genoux vers l’extérieur.',
  'landing_stiff': 'Réception souple, plie les genoux.',
  'trunk': 'Buste plus droit.',
  'rom_top': 'Tends les bras en haut.',
  'depth': 'Plus bas.',
  'rom_bottom': 'Descends jusqu’à 90° au coude.',
};

/// What could be said after one repetition, before priorities and cooldowns.
List<Cue> cuesForRep(
  Thresholds t,
  SessionRep rep, {
  required int count,
  int? target,
  int setCount = 0,
}) {
  final cues = <Cue>[
    for (final code in rep.errors)
      if (_codeKinds[code] case final kind?) Cue(kind, _phrases[code]!),
  ];
  final fatigue = rep.fatigue;
  if (fatigue != null && fatigue.alert) {
    cues.add(
      Cue(
        CueKind.tempo,
        'Fatigue : ${fatigue.lossPct.round()} % de vitesse en moins. Pense à t’arrêter.',
      ),
    );
  }
  final descent = rep.tempo?.descentS;
  if (rep.counted &&
      descent != null &&
      descent < t.value('voice_coach', 'fast_descent_s')) {
    cues.add(const Cue(CueKind.tempo, 'Descends plus lentement.'));
  }
  if (rep.counted && rep.errors.isEmpty) {
    final left = target == null ? null : target - setCount;
    if (left != null && left > 0 && left <= 3) {
      cues.add(
        Cue(
          CueKind.encouragement,
          left == 1 ? 'Dernière !' : 'Plus que $left !',
        ),
      );
    } else if (count % t.value('voice_coach', 'encourage_every').round() == 0) {
      cues.add(Cue(CueKind.encouragement, '$count. Super !'));
    } else {
      cues.add(Cue(CueKind.encouragement, '$count'));
    }
  }
  return cues;
}

class VoiceCoach {
  VoiceCoach(this.t)
    : _maxWaitUs = t.value('voice_coach', 'max_wait_s') * 1e6,
      _charsPerS = t.value('voice_coach', 'chars_per_s');

  final Thresholds t;
  final double _maxWaitUs, _charsPerS;
  final _pending = <(int, Cue)>[];
  final _lastSaid = <CueKind, int>{};
  Cue? _speaking;
  int _speakingUntil = 0;

  double _cooldownUs(CueKind kind) =>
      ((t.data['voice_coach'] as Map)['cooldown_s'][kind.name] as num)
          .toDouble() *
      1e6;

  void offer(List<Cue> cues, int tUs) {
    for (final cue in cues) {
      _pending.add((tUs, cue));
    }
  }

  /// The cue to say now (and its haptic), or null; call on every image.
  Cue? next(int tUs) {
    _pending.removeWhere((p) => tUs - p.$1 > _maxWaitUs);
    if (_speaking != null && tUs >= _speakingUntil) _speaking = null;
    Cue? best;
    for (final (_, cue) in _pending) {
      final last = _lastSaid[cue.kind];
      if (last != null && tUs - last < _cooldownUs(cue.kind)) continue;
      if (best == null || cue.kind.index < best.kind.index) best = cue;
    }
    if (best == null) return null;
    final busy = _speaking;
    if (busy != null && best.kind.index >= busy.kind.index) return null;
    // Said: everything of the same kind that was waiting is now redundant.
    final kind = best.kind;
    _pending.removeWhere((p) => p.$2.kind == kind);
    _lastSaid[kind] = tUs;
    _speaking = best;
    _speakingUntil = tUs + (best.text.length / _charsPerS * 1e6).round();
    return best;
  }
}
