/// Immersive session HUD: velocity-based training bar, camera-angle assistant, active rest.
/// Zones and limits come from config/thresholds.json (`fatigue`), never from this file.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import 'studio_widgets.dart';
import 'theme.dart';

enum VbtZone { explosive, slowing, fatigue }

/// Velocity loss against the best repetition of the set: explosive under `fatigue.vl_warn_pct`,
/// slowing under `fatigue.vl_alert_pct`, fatigue beyond.
VbtZone vbtZone(double lossPct, Thresholds t) {
  if (lossPct >= t.value('fatigue', 'vl_alert_pct')) return VbtZone.fatigue;
  if (lossPct >= t.value('fatigue', 'vl_warn_pct')) return VbtZone.slowing;
  return VbtZone.explosive;
}

Color vbtColour(VbtZone zone) => switch (zone) {
  VbtZone.explosive => Studio.good,
  VbtZone.slowing => Studio.warn,
  VbtZone.fatigue => Studio.bad,
};

/// M10 + D2: what to tell the user about the phone's angle; null when the view is right.
String? cameraAdvice(String view, String? detected, bool oblique) {
  if (detected != null && detected != view) {
    return 'Vous semblez être ${detected == 'face' ? 'de face' : 'de profil'} : '
        'les conseils supposent ${view == 'face' ? 'de face' : 'de profil'}.';
  }
  if (!oblique) return null;
  return view == 'profil'
      ? 'Tournez-vous un peu plus de profil : en biais, la profondeur est mal jugée.'
      : 'Placez-vous bien face au téléphone.';
}

/// Ascent speed of the last repetition against the best one of the set.
class VbtBar extends StatelessWidget {
  const VbtBar({
    super.key,
    required this.speed,
    required this.best,
    required this.lossPct,
    required this.thresholds,
    this.width = 150,
  });

  final double speed, best, lossPct;
  final Thresholds thresholds;
  final double width;

  @override
  Widget build(BuildContext context) {
    final zone = vbtZone(lossPct, thresholds);
    final colour = vbtColour(zone);
    final fraction = best <= 0 ? 0.0 : (speed / best).clamp(0.0, 1.0);
    return Semantics(
      label:
          'Vitesse de remontée ${speed.round()} degrés par seconde, '
          '${lossPct.round()} % sous la meilleure',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text(
                  'VITESSE',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: Studio.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${speed.round()} °/s',
                      style: TextStyle(
                        color: colour,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: Studio.tabular,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 10,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const ColoredBox(color: Studio.surfaceHigh),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: fraction,
                      child: ColoredBox(color: colour),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              lossPct <= 0.5
                  ? 'meilleure de la série'
                  : '−${lossPct.round()} % vs meilleure',
              style: const TextStyle(fontSize: 12, color: Studio.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen rest between sets: countdown ring, last set, next target, skip button.
class RestOverlay extends StatelessWidget {
  const RestOverlay({
    super.key,
    required this.remainingS,
    required this.totalS,
    required this.finishedSet,
    required this.finishedCount,
    required this.nextSet,
    required this.sets,
    required this.onSkip,
    this.onExtend,
    this.extendS,
    this.target,
  });

  final double remainingS;
  final int totalS, finishedSet, finishedCount, nextSet, sets;
  final int? target;
  final VoidCallback onSkip;

  /// "+N s": a little more rest; null hides the button.
  final VoidCallback? onExtend;
  final int? extendS;

  @override
  Widget build(BuildContext context) {
    final fraction = totalS <= 0 ? 0.0 : (remainingS / totalS).clamp(0.0, 1.0);
    return ColoredBox(
      color: const Color(0xEB0B0F14),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'REPOS',
                  style: TextStyle(
                    letterSpacing: 2,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Studio.info,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox.square(
                  dimension: 180,
                  child: CustomPaint(
                    painter: RingPainter(
                      fraction: fraction,
                      colour: Studio.info,
                    ),
                    child: Center(
                      child: Text(
                        'Repos : ${math.max(0, remainingS.ceil())} s',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          fontFeatures: Studio.tabular,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                StudioCard(
                  child: Column(
                    children: [
                      Text(
                        'Série $finishedSet terminée : '
                        '$finishedCount répétition${finishedCount > 1 ? 's' : ''}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Prochaine : série $nextSet / $sets'
                        '${target == null ? '' : ' · objectif $target'}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 16,
                          color: Studio.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onExtend != null && extendS != null)
                      OutlinedButton.icon(
                        onPressed: onExtend,
                        icon: const Icon(Icons.more_time_rounded),
                        label: Text('+$extendS s'),
                      ),
                    FilledButton.icon(
                      onPressed: onSkip,
                      icon: const Icon(Icons.skip_next_rounded),
                      label: const Text('Passer le repos'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One bead per repetition of the current set, live: green to red by score, hollow red
/// when refused. Shows at a glance whether the set is getting worse.
class RepBeads extends StatelessWidget {
  const RepBeads({super.key, required this.beads, this.max = 12});

  /// (counted, score 0-100 or null when not measurable), oldest first.
  final List<(bool, double?)> beads;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = beads.length <= max
        ? beads
        : beads.sublist(beads.length - max);
    final refused = beads.where((b) => !b.$1).length;
    return Semantics(
      label:
          'Répétitions de la série : ${beads.length - refused} comptées, '
          '$refused refusées',
      excludeSemantics: true,
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (var i = 0; i < shown.length; i++)
            TweenAnimationBuilder<double>(
              key: ValueKey(beads.length - shown.length + i),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutBack,
              builder: (context, s, child) =>
                  Transform.scale(scale: s, child: child),
              child: _bead(shown[i]),
            ),
        ],
      ),
    );
  }

  Widget _bead((bool, double?) b) {
    final (counted, score) = b;
    final colour = !counted
        ? Studio.bad
        : score == null
        ? Studio.accent
        : scoreColour(score);
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: counted ? colour : null,
        border: Border.all(color: colour, width: 2),
      ),
    );
  }
}

/// Face view: how far apart the two knee angles are right now. The band uses the score's
/// own scale (`score.symmetry_scale_deg`, `score.good_part`, `score.weak_part`), so the
/// live colour and the bilan's symmetry sub-score always agree.
enum SymmetryBand { good, warn, bad }

/// (difference in degrees, the more bent side 'gauche'/'droite' or null when even, band);
/// null when a knee is not seen (never guessed).
(double, String?, SymmetryBand)? symmetryReading(
  double? left,
  double? right,
  Thresholds t,
) {
  if (left == null || right == null) return null;
  final diff = (left - right).abs();
  final part = 100 * (1 - diff / t.value('score', 'symmetry_scale_deg'));
  final band = part >= t.value('score', 'good_part')
      ? SymmetryBand.good
      : part >= t.value('score', 'weak_part')
      ? SymmetryBand.warn
      : SymmetryBand.bad;
  final side = diff < 1
      ? null
      : left < right
      ? 'gauche'
      : 'droite';
  return (diff, side, band);
}

class SymmetryBar extends StatelessWidget {
  const SymmetryBar({
    super.key,
    required this.left,
    required this.right,
    required this.thresholds,
    this.width = 150,
  });

  final double? left, right;
  final Thresholds thresholds;
  final double width;

  @override
  Widget build(BuildContext context) {
    final r = symmetryReading(left, right, thresholds);
    if (r == null) return const SizedBox.shrink();
    final (diff, side, band) = r;
    final colour = switch (band) {
      SymmetryBand.good => Studio.good,
      SymmetryBand.warn => Studio.warn,
      SymmetryBand.bad => Studio.bad,
    };
    final scale = thresholds.value('score', 'symmetry_scale_deg');
    // Marker: centre = even; toward the more bent knee, full side at the scale.
    final offset = ((left! - right!) / scale).clamp(-1.0, 1.0);
    final text = side == null
        ? 'genoux égaux'
        : 'genou $side plus fléchi de ${diff.round()}°';
    return Semantics(
      label: 'Symétrie : $text',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Text(
                  'SYMÉTRIE',
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: Studio.muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${diff.round()}°',
                      style: TextStyle(
                        color: colour,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        fontFeatures: Studio.tabular,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 12,
              child: Stack(
                children: [
                  Positioned.fill(
                    top: 3,
                    bottom: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Studio.surfaceHigh,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.center,
                    child: Container(width: 2, color: Studio.muted),
                  ),
                  // Person's left knee more bent: marker to the left half.
                  AnimatedAlign(
                    duration: const Duration(milliseconds: 120),
                    alignment: Alignment(offset, 0),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: colour,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Studio.muted),
            ),
          ],
        ),
      ),
    );
  }
}
