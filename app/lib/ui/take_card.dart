/// Lab: the verdict card shown right after a take.
library;

import 'package:material_ui/material_ui.dart';

import '../session/take_quality.dart';
import 'studio_widgets.dart';
import 'theme.dart';

class TakeDiagnosticCard extends StatelessWidget {
  const TakeDiagnosticCard({
    super.key,
    required this.diagnostic,
    this.name,
    this.onReplay,
  });

  final TakeDiagnostic diagnostic;
  final String? name;

  /// Replays the take in the coach; null hides the button.
  final VoidCallback? onReplay;

  @override
  Widget build(BuildContext context) {
    final d = diagnostic;
    return StudioCard(
      tone: d.valid ? StudioTone.success : StudioTone.warn,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                d.valid ? Icons.verified_rounded : Icons.replay_rounded,
                color: d.valid ? Studio.good : Studio.warn,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  d.valid ? 'Prise valide ✓' : 'À refaire',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: d.valid ? Studio.good : Studio.warn,
                  ),
                ),
              ),
            ],
          ),
          if (name != null)
            Text(
              name!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Studio.muted, fontSize: 12),
            ),
          const SizedBox(height: 6),
          Text(
            '${d.seconds.toStringAsFixed(1)} s · '
            '${d.fps?.toStringAsFixed(1) ?? '?'} img/s · '
            'squelette complet ${(100 * d.completeShare).round()} %'
            '${d.counted == null ? '' : ' · ${d.counted} rép. comptées'}'
            '${d.counted == null || d.expectedReps == null ? '' : ' / ${d.expectedReps} annoncées'}',
            style: const TextStyle(fontFeatures: Studio.tabular),
          ),
          for (final p in d.problems)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $p', style: const TextStyle(color: Studio.warn)),
            ),
          if (onReplay != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onReplay,
                icon: const Icon(Icons.replay_rounded),
                label: const Text('Rejouer dans le coach'),
              ),
            ),
        ],
      ),
    );
  }
}
