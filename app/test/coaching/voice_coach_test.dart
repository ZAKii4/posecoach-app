// B2: priorities, cooldowns, stale cues, interruptions and the sentences of a repetition.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/fatigue.dart';
import 'package:posecoach/coaching/tempo.dart';
import 'package:posecoach/coaching/voice_coach.dart';
import 'package:posecoach/core/thresholds.dart';
import 'package:posecoach/session/session_controller.dart';

final t = Thresholds.parse(File('assets/thresholds.json').readAsStringSync());
const s = 1000000;

SessionRep rep({
  bool counted = true,
  List<String> errors = const [],
  double descent = 1.0,
  FatigueUpdate? fatigue,
}) => SessionRep(
  1,
  counted,
  errors,
  0,
  2 * s,
  fatigue,
  null,
  null,
  RepTempo(descent, 0.2, 0.8, 90, 80),
);

void main() {
  test('the highest priority is said first, then the next one once free', () {
    final coach = VoiceCoach(t);
    coach.offer(const [
      Cue(CueKind.encouragement, '3'),
      Cue(CueKind.depth, 'Plus bas.'),
      Cue(CueKind.safety, 'Genoux vers l’extérieur.'),
    ], 0);
    expect(coach.next(0)!.kind, CueKind.safety);
    // Still speaking: nothing of lower priority interrupts.
    expect(coach.next(s ~/ 2), isNull);
    expect(coach.next(2 * s)!.kind, CueKind.depth);
  });

  test('a cue older than max_wait_s is dropped', () {
    final coach = VoiceCoach(t);
    coach.offer(const [Cue(CueKind.tempo, 'Descends plus lentement.')], 0);
    expect(coach.next(4 * s), isNull);
  });

  test('the cooldown of a kind blocks a repeat, not the other kinds', () {
    final coach = VoiceCoach(t);
    coach.offer(const [Cue(CueKind.depth, 'Plus bas.')], 0);
    expect(coach.next(0), isNotNull);
    coach.offer(const [Cue(CueKind.depth, 'Plus bas.')], 2 * s);
    coach.offer(const [Cue(CueKind.posture, 'Buste plus droit.')], 2 * s);
    expect(coach.next(2 * s)!.kind, CueKind.posture);
    expect(coach.next(4 * s), isNull); // depth still cooling down (6 s)
    coach.offer(const [Cue(CueKind.depth, 'Plus bas.')], 7 * s);
    expect(coach.next(7 * s)!.kind, CueKind.depth);
  });

  test('safety interrupts a lower-priority sentence', () {
    final coach = VoiceCoach(t);
    coach.offer(const [Cue(CueKind.encouragement, '4. Super !')], 0);
    expect(coach.next(0)!.kind, CueKind.encouragement);
    coach.offer(const [
      Cue(CueKind.safety, 'Réception souple, plie les genoux.'),
    ], s ~/ 10);
    expect(coach.next(s ~/ 10)!.kind, CueKind.safety);
  });

  test('haptics differ by kind', () {
    expect(const Cue(CueKind.safety, '').haptic, Haptic.double);
    expect(const Cue(CueKind.encouragement, '').haptic, Haptic.light);
  });

  test('sentences of a repetition', () {
    expect(
      cuesForRep(
        t,
        rep(errors: ['depth'], counted: false),
        count: 2,
      ).map((c) => c.text),
      ['Plus bas.'],
    );
    expect(cuesForRep(t, rep(), count: 3).single.text, '3. Super !');
    expect(cuesForRep(t, rep(), count: 4).single.text, '4');
    expect(
      cuesForRep(t, rep(), count: 8, target: 10, setCount: 8).single.text,
      'Plus que 2 !',
    );
    expect(
      cuesForRep(t, rep(), count: 9, target: 10, setCount: 9).single.text,
      'Dernière !',
    );
    final fast = cuesForRep(t, rep(descent: 0.3), count: 1);
    expect(fast.map((c) => c.kind), contains(CueKind.tempo));
    final tired = cuesForRep(
      t,
      rep(fatigue: const FatigueUpdate(50, 80, 37.5, true)),
      count: 1,
    );
    expect(tired.first.text, startsWith('Fatigue : 38 %'));
  });
}
