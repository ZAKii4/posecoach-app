/// Home header: the personal dashboard from the real history, or a welcome when empty.
library;

import 'package:material_ui/material_ui.dart';

import '../session/dashboard.dart';
import 'session_screen.dart' show exerciseLabels;
import 'studio_widgets.dart';
import 'theme.dart';

class DashboardHeader extends StatelessWidget {
  const DashboardHeader({
    super.key,
    required this.dashboard,
    this.weeklyGoal = 0,
    this.onOpen,
  });

  /// Opens the history from any card of the dashboard; null: not tappable.
  final VoidCallback? onOpen;

  final Dashboard dashboard;

  /// Repetitions to reach over 7 rolling days (0: no goal card).
  final int weeklyGoal;

  Widget _goal() {
    final done = dashboard.reps7d;
    final reached = done >= weeklyGoal;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: StudioCard(
        onTap: onOpen,
        tone: reached ? StudioTone.success : StudioTone.neutral,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 40,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: (done / weeklyGoal).clamp(0, 1)),
                duration: Studio.motion,
                curve: Curves.easeOutCubic,
                builder: (context, f, _) => CustomPaint(
                  painter: RingPainter(
                    fraction: f,
                    colour: reached ? Studio.good : Studio.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                reached
                    ? 'Objectif des 7 jours atteint ✓ ($done / $weeklyGoal rép.)'
                    : 'Objectif 7 jours : $done / $weeklyGoal rép. · '
                          'encore ${weeklyGoal - done}',
                semanticsLabel: reached
                    ? 'Objectif des 7 jours atteint'
                    : 'Objectif des 7 jours : $done répétitions sur $weeklyGoal',
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = dashboard;
    if (d.empty) {
      return const StudioCard(
        child: Row(
          children: [
            Icon(Icons.bolt_rounded, color: Studio.accent, size: 32),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Première séance ? Tes séries, records et progrès '
                'apparaîtront ici, mesurés, jamais estimés.',
              ),
            ),
          ],
        ),
      );
    }
    final record = d.lastRecord;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: onOpen != null,
          label: onOpen == null ? null : 'Ouvrir l’historique',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            child: Row(
              children: [
                Expanded(
                  child: MetricTile(
                    icon: Icons.local_fire_department_rounded,
                    label: 'Série',
                    value: '${d.streakDays}',
                    unit: d.streakDays > 1 ? 'jours' : 'jour',
                    caption: d.bestStreakDays > d.streakDays
                        ? 'record ${d.bestStreakDays}'
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MetricTile(
                    icon: Icons.repeat_rounded,
                    label: 'Rép. 7 j',
                    value: '${d.reps7d}',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MetricTile(
                    icon: Icons.speed_rounded,
                    label: 'Score 7 j',
                    value: d.meanScore7d == null
                        ? '–'
                        : '${d.meanScore7d!.round()}',
                    unit: d.meanScore7d == null ? null : '/100',
                  ),
                ),
              ],
            ),
          ),
        ),
        if (record != null) ...[
          const SizedBox(height: 8),
          StudioCard(
            onTap: onOpen,
            tone: StudioTone.record,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.emoji_events_rounded, color: Studio.record),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Dernier record : ${exerciseLabels[record.exercise] ?? record.exercise}, '
                    '${record.reps} répétitions '
                    '(${record.date.day}/${record.date.month})',
                  ),
                ),
              ],
            ),
          ),
        ],
        if (weeklyGoal > 0) _goal(),
      ],
    );
  }
}
