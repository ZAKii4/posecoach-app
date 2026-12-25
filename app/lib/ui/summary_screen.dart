import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/thresholds.dart';
import '../session/advice.dart';
import '../session/heat_map.dart';
import '../session/review.dart';
import '../session/session_controller.dart';
import '../session/session_report.dart';
import '../session/achievements.dart';
import '../session/history.dart';
import 'charts.dart';
import 'rep_timeline.dart';
import 'bilan_card.dart';
import 'studio_widgets.dart';
import 'review_screen.dart';
import 'theme.dart';
import 'session_screen.dart' show exerciseLabels;

String _zoneText(HeatZone z) => switch (z.level) {
  HeatLevel.unmeasured => 'non mesuré dans cette vue',
  _ =>
    '${(100 * z.rate!).round()} % des tentatives'
        '${z.rate == 0 ? '' : ' (${z.codes.map((c) => errorShortLabels[c] ?? c).join(', ')})'}',
};

List<Widget> _heatMap(BuildContext context, List<HeatZone> zones) => [
  const SizedBox(height: 16),
  Text(
    'Carte des articulations',
    style: Theme.of(context).textTheme.titleMedium,
  ),
  const Text(
    'Vert : moins de 10 % des tentatives en faute · ambre : moins de 30 % · '
    'rouge : au-delà · gris : non mesuré',
    style: TextStyle(color: Studio.muted, fontSize: 13),
  ),
  Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        key: const Key('heat_map'),
        width: 110,
        height: 220,
        child: CustomPaint(painter: BodyHeatPainter(zones)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final z in zones)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.circle, size: 12, color: heatColour(z.level)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${z.label} : ${_zoneText(z)}')),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  ),
];

/// The bilan of a session (F7): count, duration, the error to work on first.
class SummaryScreen extends StatelessWidget {
  const SummaryScreen({
    super.key,
    required this.summary,
    this.review,
    this.thresholds,
    this.trace = const [],
    this.reps = const [],
    this.saveJson,
    this.previous,
    this.saveImage,
  });

  /// Writes the bilan card PNG and returns where; null: Documents/exports.
  final Future<String> Function(String name, List<int> png)? saveImage;

  static Future<String> _documentsPng(String name, List<int> png) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/exports');
    await folder.create(recursive: true);
    await File('${folder.path}/$name').writeAsBytes(png, flush: true);
    return 'Fichiers > PoseCoach > exports > $name';
  }

  void _openCard(BuildContext context) {
    final earlier = previous;
    final records = earlier == null
        ? const <String>[]
        : [
            for (final r in newRecords(
              earlier,
              HistoryEntry.of(
                summary,
                DateTime.now(),
                summary.view ?? 'profil',
              ),
            ))
              r.text,
          ];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BilanCardScreen(
          card: BilanCard(
            summary: summary,
            reps: reps,
            date: DateTime.now(),
            records: records,
          ),
          save: saveImage ?? _documentsPng,
        ),
      ),
    );
  }

  /// The sessions saved before this one: records, trophies and the score delta. Null when
  /// there is no history (nothing is claimed then).
  final List<HistoryEntry>? previous;

  /// B3: counting angle over the session and every attempt, for the curve and the export.
  final List<(int, double)> trace;
  final List<SessionRep> reps;

  /// Writes the exported JSON and returns where; null: the app's Documents folder
  /// (visible in the Files app). Tests pass a fake.
  final Future<String> Function(String name, String json)? saveJson;

  static Future<String> _documents(String name, String json) async {
    final dir = await getApplicationDocumentsDirectory();
    final folder = Directory('${dir.path}/exports');
    await folder.create(recursive: true);
    final file = File('${folder.path}/$name');
    await file.writeAsString(json);
    return 'Fichiers > PoseCoach > exports > $name';
  }

  Future<void> _export(BuildContext context, Thresholds t) async {
    final now = DateTime.now();
    final stamp = now.toIso8601String().substring(0, 19).replaceAll(':', '-');
    final messenger = ScaffoldMessenger.of(context);
    try {
      final where = await (saveJson ?? _documents)(
        'seance_${summary.exercise}_$stamp.json',
        sessionJson(summary, reps, t, now),
      );
      await Clipboard.setData(ClipboardData(text: sessionText(summary, t)));
      messenger.showSnackBar(
        SnackBar(content: Text('Résumé copié · JSON enregistré : $where')),
      );
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Export impossible : $e')));
    }
  }

  final SessionSummary summary;

  /// F6: best and worst repetition to replay; needs [thresholds] for the ghost.
  final SessionReview? review;
  final Thresholds? thresholds;

  @override
  Widget build(BuildContext context) {
    final main = summary.mainError;
    final minutes = summary.seconds ~/ 60;
    final seconds = (summary.seconds % 60).round();
    return Scaffold(
      appBar: AppBar(title: const Text('Bilan')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            exerciseLabels[summary.exercise] ?? summary.exercise,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 16),
          ..._achievements(context),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  '${summary.counted} répétitions',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: Studio.tabular,
                  ),
                ),
              ),
              if (summary.meanScore?.total case final total?)
                // Fixed width: with large text the caption wraps instead of
                // squeezing the repetition count to nothing.
                SizedBox(
                  width: 120,
                  child: Column(
                    children: [
                      ScoreRing(score: total, size: 108),
                      if (_delta(total) case final d?) ...[
                        const SizedBox(height: 6),
                        DeltaBadge(delta: d, unit: 'pts'),
                        const Text(
                          'vs dernière séance',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Studio.muted, fontSize: 12),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          Text('${summary.attempts} tentatives · $minutes min $seconds s'),
          if (summary.strict)
            const Text('Mode strict : seules les répétitions propres comptent'),
          if (summary.setCounts.length > 1 || summary.targetReps != null)
            Text(
              'Séries : ${summary.setCounts.join(' · ')}'
              '${summary.targetReps == null ? '' : ' (objectif ${summary.targetReps})'}'
              '${summary.bestStreak > 1 ? ' · ${summary.bestStreak} séries d’affilée à l’objectif' : ''}',
            ),
          if (summary.meanRegularity case final r?)
            Text('Régularité moyenne : ${r.round()} / 100'),
          if (summary.meanTempo case final t?)
            Text(
              'Amplitude moyenne : ${t.rangeDeg.round()}° · '
              'tempo moyen ${t.notation} s (descente-pause-montée)',
            ),
          if (summary.meanShoulderRatio case final r?)
            Text(
              'Trajet des épaules : ${r.toStringAsFixed(2)} '
              '(écart horizontal / descente ; 0 = vertical)',
            ),
          if (summary.bestJumpM case final jump?)
            Text('Meilleur saut estimé : ${(jump * 100).round()} cm'),
          if (summary.maxLossPct > 0)
            Text(
              'Perte de vitesse maximale : ${summary.maxLossPct.round()} %'
              '${summary.fatigueAlerts > 0 ? ' · fatigue signalée ${summary.fatigueAlerts}×' : ''}',
            ),
          if (summary.atypicalReps > 0)
            Text(
              'Répétitions atypiques (Mahalanobis) : ${summary.atypicalReps}',
              style: const TextStyle(color: Studio.warn),
            ),
          if (reps.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Répétition par répétition',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Touchez une carte pour la revoir.',
              style: TextStyle(color: Studio.muted, fontSize: 13),
            ),
            const SizedBox(height: 8),
            RepTimeline(
              reps: reps,
              onOpen: (i) {
                final clip = review?.clipFor(i);
                final t = thresholds;
                if (clip == null || t == null) return false;
                final best = review?.best;
                _open(
                  context,
                  clip,
                  'Répétition n°${i + 1}',
                  t,
                  best == null || best.index == i ? null : best,
                );
                return true;
              },
            ),
          ],
          if (thresholds case final t?) ...[
            const SizedBox(height: 16),
            Card(
              color: Studio.surfaceHigh,
              child: ListTile(
                leading: const Icon(Icons.flag_rounded, color: Studio.accent),
                title: const Text('Priorité n°1'),
                subtitle: Text(
                  priorityOne(summary, t),
                  style: const TextStyle(fontSize: 17, color: Studio.text),
                ),
              ),
            ),
          ],
          if ((summary.meanScore, thresholds) case (
            final score?,
            final t?,
          )) ...[
            const SizedBox(height: 12),
            Text(
              'Score par critère',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ScoreBars(score, t),
            const SizedBox(height: 12),
            Text(
              'Profil biomécanique',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(
              key: const Key('radar'),
              height: 220,
              child: CustomPaint(
                size: Size.infinite,
                painter: RadarPainter(score.parts),
              ),
            ),
          ],
          if (thresholds case final t?)
            ..._heatMap(context, heatZones(summary, t)),
          if ((thresholds, trace.length >= 2) case (final t?, true)) ...[
            const SizedBox(height: 16),
            Text(
              'Angle pendant la séance',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Zone verte : profondeur visée · traits : répétitions '
              '(vert comptée, rouge non comptée)',
              style: TextStyle(color: Studio.muted, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 160,
              child: CustomPaint(
                size: Size.infinite,
                painter: AngleChartPainter(
                  trace: trace,
                  reps: reps,
                  up: t.value(summary.exercise, 'angle_up'),
                  down: t.value(summary.exercise, 'angle_down'),
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          if (main == null)
            const Text('Aucune erreur détectée. Beau travail !')
          else ...[
            Text(
              'À travailler en priorité',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(advice[main] ?? main, style: const TextStyle(fontSize: 18)),
            const SizedBox(height: 12),
            for (final entry in summary.errorCounts.entries)
              Text('${advice[entry.key] ?? entry.key} (${entry.value}×)'),
          ],
          if ((review, thresholds) case (final r?, final t?)) ...[
            const SizedBox(height: 24),
            if (r.best case final best?)
              OutlinedButton(
                onPressed: () =>
                    _open(context, best, 'Meilleure répétition', t, null),
                child: Text('Revoir la meilleure (n°${best.index + 1})'),
              ),
            if (r.worst case final worst?)
              OutlinedButton(
                onPressed: () =>
                    _open(context, worst, 'Répétition à travailler', t, r.best),
                child: Text(
                  'Revoir celle à travailler (n°${worst.index + 1})'
                  '${r.best == null ? '' : ', comparée à la meilleure'}',
                ),
              ),
          ],
          if (thresholds case final t?) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => _export(context, t),
              icon: const Icon(Icons.ios_share),
              label: const Text('Exporter la séance (texte + JSON)'),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _openCard(context),
            icon: const Icon(Icons.image_outlined),
            label: const Text('Carte du bilan (image)'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            child: const Text('Retour à l’accueil'),
          ),
        ],
      ),
    );
  }

  /// Points against the latest scored session of the same exercise; null without one.
  double? _delta(double total) {
    final earlier = previous;
    if (earlier == null) return null;
    final last = previousScored(earlier, summary.exercise)?.meanScore;
    return last == null ? null : total - last;
  }

  /// New personal records and newly unlocked trophies, from the real history only.
  List<Widget> _achievements(BuildContext context) {
    final earlier = previous;
    if (earlier == null) return const [];
    final now = HistoryEntry.of(
      summary,
      DateTime.now(),
      summary.view ?? 'profil',
    );
    final records = newRecords(earlier, now);
    final unlocked = <Trophy>[];
    final t = thresholds;
    if (t != null && worthKeeping(summary)) {
      final before = {
        for (final x in trophies(earlier, t))
          if (x.unlocked) x.id,
      };
      unlocked.addAll(
        trophies([
          ...earlier,
          now,
        ], t).where((x) => x.unlocked && !before.contains(x.id)),
      );
    }
    if (records.isEmpty && unlocked.isEmpty) return const [];
    return [
      StudioCard(
        key: const Key('record_banner'),
        tone: StudioTone.record,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (records.isNotEmpty) ...[
              const Row(
                children: [
                  Icon(Icons.emoji_events_rounded, color: Studio.record),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nouveau record personnel !',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Studio.record,
                      ),
                    ),
                  ),
                ],
              ),
              for (final r in records)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(r.text),
                ),
            ],
            for (final x in unlocked)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    const Icon(
                      Icons.military_tech_rounded,
                      color: Studio.good,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Trophée débloqué : ${x.name}')),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  void _open(
    BuildContext context,
    ReviewClip clip,
    String title,
    Thresholds thresholds,
    ReviewClip? reference,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewScreen(
        clip: clip,
        title: title,
        thresholds: thresholds,
        exercise: summary.exercise,
        reference: reference,
      ),
    ),
  );
}
