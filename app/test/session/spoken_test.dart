// The closing sentence of a session.
import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/coaching/score.dart';
import 'package:posecoach/session/session_controller.dart';
import 'package:posecoach/session/spoken.dart';

void main() {
  SessionSummary s(int counted, {double? score}) => SessionSummary(
    exercise: 'squat',
    counted: counted,
    attempts: counted + 1,
    errorCounts: const {},
    seconds: 60,
    meanScore: score == null
        ? null
        : RepScore(null, null, null, null, null, score),
  );

  test('counts, singular and plural, score only when measured', () {
    expect(spokenSummary(s(0)), 'Séance terminée : aucune répétition comptée.');
    expect(spokenSummary(s(1)), 'Séance terminée : 1 répétition.');
    expect(
      spokenSummary(s(12, score: 81.6)),
      'Séance terminée : 12 répétitions. Score moyen 82.',
    );
  });
}
