/// Bilan: one compact card per attempt (#1..#N): counted, refused or atypical, score, lowest
/// angle, tempo and faults. A tap opens that repetition in the pro review.
library;

import 'package:material_ui/material_ui.dart';

import '../session/heat_map.dart' show errorShortLabels;
import '../session/session_controller.dart';
import 'theme.dart';

enum RepStatus { counted, refused, atypical }

RepStatus repStatus(SessionRep rep) {
  if (!rep.counted) return RepStatus.refused;
  if (rep.anomaly?.atypical ?? false) return RepStatus.atypical;
  return RepStatus.counted;
}

class RepTimeline extends StatelessWidget {
  const RepTimeline({super.key, required this.reps, this.onOpen});

  final List<SessionRep> reps;

  /// Opens attempt i in the review; null (or returning false) when its images are not kept.
  final bool Function(int index)? onOpen;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('rep_timeline'),
    height: 150,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: reps.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, i) => _RepCard(
        rep: reps[i],
        number: i + 1,
        onTap: onOpen == null ? null : () => onOpen!(i),
      ),
    ),
  );
}

class _RepCard extends StatelessWidget {
  const _RepCard({required this.rep, required this.number, this.onTap});

  final SessionRep rep;
  final int number;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final status = repStatus(rep);
    final (colour, icon, label) = switch (status) {
      RepStatus.counted => (Studio.good, Icons.check_circle_rounded, 'comptée'),
      RepStatus.refused => (Studio.bad, Icons.cancel_rounded, 'refusée'),
      RepStatus.atypical => (Studio.warn, Icons.help_rounded, 'atypique'),
    };
    final score = rep.score?.total;
    final low = rep.tempo?.minAngle;
    return Semantics(
      button: onTap != null,
      label: 'Répétition $number, $label',
      child: Material(
        color: Studio.surface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            width: 128,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colour.withValues(alpha: 0.6)),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 106,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          '#$number',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            fontFeatures: Studio.tabular,
                          ),
                        ),
                        const Spacer(),
                        Icon(icon, color: colour, size: 18),
                      ],
                    ),
                    Text(label, style: TextStyle(color: colour, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      score == null ? 'score –' : 'score ${score.round()}',
                      style: const TextStyle(fontFeatures: Studio.tabular),
                    ),
                    Text(
                      low == null ? 'bas –' : 'bas ${low.round()}°',
                      style: const TextStyle(
                        color: Studio.muted,
                        fontFeatures: Studio.tabular,
                      ),
                    ),
                    if (rep.tempo case final t?)
                      Text(
                        t.notation,
                        style: const TextStyle(
                          color: Studio.muted,
                          fontSize: 12,
                          fontFeatures: Studio.tabular,
                        ),
                      ),
                    if (rep.errors.isNotEmpty)
                      Text(
                        rep.errors
                            .map((c) => errorShortLabels[c] ?? c)
                            .join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Studio.warn,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
