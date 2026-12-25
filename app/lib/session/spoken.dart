/// The sentence said when a session ends: what was counted and, only when measured,
/// the mean score. Kept short (it plays while the bilan opens).
library;

import 'session_controller.dart';

String spokenSummary(SessionSummary s) {
  final reps = switch (s.counted) {
    0 => 'aucune répétition comptée',
    1 => '1 répétition',
    final n => '$n répétitions',
  };
  final score = s.meanScore?.total;
  return 'Séance terminée : $reps.'
      '${score == null ? '' : ' Score moyen ${score.round()}.'}';
}
