/// The session as a picture: a card the athlete can keep or send to a coach. Rendered on
/// the phone, saved as PNG in Files > PoseCoach > exports; nothing leaves the phone by itself.
/// It shows only numbers about the movement (no camera image, no name).
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../session/session_controller.dart';
import 'session_hud.dart' show RepBeads;
import 'session_screen.dart' show exerciseLabels;
import 'studio_widgets.dart';
import 'theme.dart';

class BilanCard extends StatelessWidget {
  const BilanCard({
    super.key,
    required this.summary,
    required this.reps,
    required this.date,
    this.records = const [],
  });

  final SessionSummary summary;
  final List<SessionRep> reps;
  final DateTime date;
  final List<String> records;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final day =
        '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
    final range = s.meanTempo?.rangeDeg;
    return Container(
      width: 360,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Studio.surfaceHigh, Studio.surfaceDeep],
        ),
        borderRadius: BorderRadius.circular(Studio.cardRadius),
        border: Border.all(color: Studio.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.accessibility_new_rounded, color: Studio.accent),
              const SizedBox(width: 6),
              const Text(
                'PoseCoach',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Studio.accent,
                ),
              ),
              const Spacer(),
              Text(day, style: const TextStyle(color: Studio.muted)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      exerciseLabels[s.exercise] ?? s.exercise,
                      style: const TextStyle(fontSize: 18, color: Studio.muted),
                    ),
                    Text(
                      '${s.counted} rép.',
                      style: const TextStyle(
                        fontSize: 44,
                        fontWeight: FontWeight.w900,
                        fontFeatures: Studio.tabular,
                      ),
                    ),
                    Text(
                      '${s.attempts} tentatives · '
                      '${s.seconds ~/ 60} min ${(s.seconds % 60).round()} s',
                      style: const TextStyle(color: Studio.muted),
                    ),
                  ],
                ),
              ),
              ScoreRing(score: s.meanScore?.total, size: 96, caption: '/100'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Amplitude',
                  value: range == null ? '–' : '${range.round()}',
                  unit: '°',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MetricTile(
                  label: s.bestJumpM != null ? 'Saut' : 'Régularité',
                  value: s.bestJumpM != null
                      ? '${(s.bestJumpM! * 100).round()}'
                      : s.meanRegularity == null
                      ? '–'
                      : '${s.meanRegularity!.round()}',
                  unit: s.bestJumpM != null ? 'cm' : '/100',
                ),
              ),
            ],
          ),
          if (reps.isNotEmpty) ...[
            const SizedBox(height: 12),
            RepBeads(
              beads: [for (final r in reps) (r.counted, r.score?.total)],
              max: 20,
            ),
          ],
          for (final r in records)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.emoji_events_rounded,
                    size: 18,
                    color: Studio.record,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      r,
                      style: const TextStyle(color: Studio.record),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Preview of the card, then "Enregistrer l'image": PNG bytes to [save].
class BilanCardScreen extends StatefulWidget {
  const BilanCardScreen({super.key, required this.card, required this.save});

  final BilanCard card;

  /// Writes the PNG and returns where it went, for the message.
  final Future<String> Function(String name, List<int> png) save;

  @override
  State<BilanCardScreen> createState() => _BilanCardScreenState();
}

class _BilanCardScreenState extends State<BilanCardScreen> {
  final _boundary = GlobalKey();
  String? _message;

  Future<void> _save() async {
    try {
      final render =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final d = widget.card.date;
      final stamp = d.toIso8601String().substring(0, 19).replaceAll(':', '-');
      final where = await widget.save(
        'bilan_${widget.card.summary.exercise}_$stamp.png',
        bytes!.buffer.asUint8List(),
      );
      if (mounted) setState(() => _message = 'Image enregistrée : $where');
    } on Object catch (e) {
      if (mounted) setState(() => _message = 'Enregistrement impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Carte du bilan')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: RepaintBoundary(key: _boundary, child: widget.card),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Seulement des chiffres sur le mouvement : aucune image de la caméra, '
          'aucun nom.',
          style: TextStyle(color: Studio.muted),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.download_rounded),
          label: const Text('Enregistrer l’image'),
        ),
        if (_message case final m?)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(m)),
      ],
    ),
  );
}
