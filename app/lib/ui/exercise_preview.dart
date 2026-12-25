/// Home: a live preview of the chosen exercise, a mini skeleton in its key pose (taken from
/// the animated demonstration, F7), the muscles worked and the recommended camera view.
library;

import 'package:material_ui/material_ui.dart';

import '../coaching/demo.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import 'skeleton_painter.dart';
import 'theme.dart';

const exerciseInfo = {
  'squat': (muscles: 'Quadriceps · fessiers · ischios', view: 'De profil'),
  'dips': (muscles: 'Triceps · pectoraux · épaules', view: 'De profil'),
  'jump_squat': (
    muscles: 'Quadriceps · fessiers · mollets (explosivité)',
    view: 'De profil',
  ),
};

/// The deepest image of the demonstration: lowest hips (squat, jump squat) or lowest
/// shoulders (dips). Null for an exercise without a demonstration.
PoseFrame? keyPose(String exercise, Thresholds thresholds) {
  final frames = demoFrames(exercise, thresholds, reps: 1);
  if (frames.isEmpty) return null;
  final joint = exercise == 'dips' ? 11 : 23;
  return frames.reduce(
    (a, b) => b.landmarks[joint].y > a.landmarks[joint].y ? b : a,
  );
}

class ExercisePreview extends StatelessWidget {
  const ExercisePreview({
    super.key,
    required this.exercise,
    required this.thresholds,
    this.objective,
  });

  final String exercise;
  final Thresholds thresholds;

  /// "Objectif : …" line (the suggestion or the chosen plan); null hides it.
  final String? objective;

  @override
  Widget build(BuildContext context) {
    final info = exerciseInfo[exercise];
    final pose = keyPose(exercise, thresholds);
    if (info == null || pose == null) return const SizedBox.shrink();
    return Row(
      children: [
        Semantics(
          label: 'Position clé de l’exercice',
          child: Container(
            width: 84,
            height: 104,
            decoration: BoxDecoration(
              color: Studio.background,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Studio.hairline),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: TweenAnimationBuilder<double>(
                key: ValueKey(exercise),
                tween: Tween(begin: 0, end: 1),
                duration: Studio.motion,
                builder: (context, t, child) =>
                    Opacity(opacity: t, child: child),
                child: CustomPaint(
                  painter: SkeletonPainter(pose, thresholds.visibilityMin),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                info.muscles,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Vue conseillée : ${info.view.toLowerCase()}',
                style: const TextStyle(color: Studio.muted),
              ),
              if (objective case final o?) ...[
                const SizedBox(height: 4),
                Text(o, style: const TextStyle(color: Studio.accent)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
