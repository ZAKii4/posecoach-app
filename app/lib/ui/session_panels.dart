/// Panels of the live session: the count and its details, the cue, the pause.
library;

import 'package:material_ui/material_ui.dart';

import '../coaching/fatigue.dart';
import '../core/thresholds.dart';
import '../session/session_controller.dart';
import 'session_hud.dart';
import 'studio_widgets.dart';
import 'theme.dart';

/// Side HUD: giant counter that bounces on each repetition, set ring, VBT bar.
class PerformanceHud extends StatelessWidget {
  const PerformanceHud({
    super.key,
    required this.update,
    required this.plan,
    required this.view,
    required this.thresholds,
    required this.velocity,
    required this.elapsedUs,
    required this.recordBeaten,
    required this.beads,
    this.wide = false,
  });

  final SessionUpdate? update;
  final WorkoutPlan plan;
  final String view;
  final Thresholds thresholds;
  final FatigueUpdate? velocity;

  /// Since the first image; null before it.
  final int? elapsedUs;
  final bool recordBeaten;
  final List<(bool, double?)> beads;

  /// Landscape: the count fills its half of the panel, details beside it.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final update = this.update, velocity = this.velocity;
    final target = plan.targetReps;
    final count = target == null ? update?.count ?? 0 : update?.set.count ?? 0;
    final counter = TweenAnimationBuilder<double>(
      key: ValueKey(count),
      tween: Tween(begin: count == 0 ? 1 : 1.22, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Semantics(
        label: 'Répétitions comptées',
        child: Text(
          target == null ? '$count' : '$count / $target',
          style: Studio.counter.copyWith(fontSize: 72),
        ),
      ),
    );
    final details = <Widget>[
      if (target != null) ...[
        const SizedBox(height: 10),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 26,
              child: CustomPaint(
                painter: RingPainter(
                  fraction: target == 0 ? 0 : count / target,
                  colour: Studio.accent,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Série ${update?.set.index ?? 1} / ${plan.sets}'
              '${plan.strict ? ' · mode strict' : ''}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                fontFeatures: Studio.tabular,
              ),
            ),
          ],
        ),
      ],
      if (elapsedUs case final elapsed?) ...[
        const SizedBox(height: 8),
        HudPill(
          icon: Icons.timer_outlined,
          text: sessionClock(elapsed),
          semanticsLabel: 'Durée de la séance ${sessionClock(elapsed)}',
        ),
      ],
      if (recordBeaten) ...[
        const SizedBox(height: 8),
        const HudPill(
          text: 'Record battu',
          icon: Icons.emoji_events_rounded,
          colour: Studio.record,
        ),
      ],
      if (beads.isNotEmpty) ...[
        const SizedBox(height: 10),
        RepBeads(beads: beads, max: 10),
      ],
      if (velocity != null) ...[
        const SizedBox(height: 14),
        VbtBar(
          speed: velocity.speed,
          best: velocity.bestSpeed,
          lossPct: velocity.lossPct,
          thresholds: thresholds,
        ),
      ],
      // Face view only: from the side, one knee hides the other.
      if (view == 'face' &&
          symmetryReading(
                update?.features?.angles['knee_l'],
                update?.features?.angles['knee_r'],
                thresholds,
              ) !=
              null) ...[
        const SizedBox(height: 14),
        SymmetryBar(
          left: update!.features!.angles['knee_l'],
          right: update.features!.angles['knee_r'],
          thresholds: thresholds,
        ),
      ],
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Studio.hudFill,
        borderRadius: BorderRadius.circular(Studio.cardRadius),
        border: Border.all(color: Studio.hairline),
      ),
      child: Padding(
        padding: EdgeInsets.all(wide ? 12 : 16),
        child: wide
            ? Row(
                spacing: 12,
                children: [
                  Expanded(
                    flex: 3,
                    child: SizedBox.expand(child: FittedBox(child: counter)),
                  ),
                  if (details.isNotEmpty)
                    Expanded(
                      flex: 2,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: details,
                        ),
                      ),
                    ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [counter, ...details],
              ),
      ),
    );
  }
}

/// The main cue, readable at 3 m, then the detail of the last repetition and the warnings.
class CueCard extends StatelessWidget {
  const CueCard({
    super.key,
    required this.cue,
    required this.good,
    this.detail,
    this.warnings = const [],
  });

  final String cue;
  final bool good;
  final String? detail;
  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    return StudioCard(
      tone: good ? StudioTone.success : StudioTone.warn,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                good ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                color: good ? Studio.good : Studio.warn,
                size: 28,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  // Only the new cue: a cue that leaves and comes back during the fade would
                  // otherwise be there twice, with the same key.
                  layoutBuilder: (current, _) =>
                      Align(alignment: Alignment.centerLeft, child: current),
                  // VoiceOver reads each new cue without the screen being touched.
                  child: Text(
                    semanticsLabel: 'Consigne : $cue',
                    cue,
                    key: ValueKey(cue),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: good ? Studio.text : Studio.warn,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (detail case final detail?) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(detail, style: const TextStyle(color: Studio.muted)),
            ),
          ],
          for (final warning in warnings) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(warning, style: const TextStyle(color: Studio.warn)),
            ),
          ],
        ],
      ),
    );
  }
}

class PauseOverlay extends StatelessWidget {
  const PauseOverlay({super.key, required this.onResume});
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Studio.hudFill,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.pause_circle_filled_rounded,
              size: 72,
              color: Studio.accent,
            ),
            const SizedBox(height: 12),
            const Text(
              'En pause',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Rien n’est compté ni jugé. Le chronomètre de la séance '
              'continue.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Studio.muted),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onResume,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Reprendre'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// m:ss from microseconds (negative clamps to 0).
String sessionClock(int micros) {
  final s = micros < 0 ? 0 : micros ~/ 1000000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
