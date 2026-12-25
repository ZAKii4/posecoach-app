import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../session/achievements.dart';
import '../session/advice.dart';
import '../session/dashboard.dart';
import '../session/history.dart';
import 'history_cards.dart';
import 'session_screen.dart' show exerciseLabels;
import 'studio_widgets.dart';
import 'theme.dart';

export 'history_cards.dart';

/// The metrics the progress chart can follow, one value per session (null: not measured).
enum HistoryMetric { score, reps, range }

const historyMetricLabels = {
  HistoryMetric.score: 'Score',
  HistoryMetric.reps: 'Répétitions',
  HistoryMetric.range: 'Amplitude',
};

double? metricOf(HistoryEntry e, HistoryMetric m) => switch (m) {
  HistoryMetric.score => e.meanScore,
  HistoryMetric.reps => e.counted.toDouble(),
  HistoryMetric.range => e.meanRangeDeg,
};

/// The measured values of [metric], oldest first; sessions without it are left out.
List<double> metricSeries(List<HistoryEntry> entries, HistoryMetric metric) {
  final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));
  return [for (final e in sorted) ?metricOf(e, metric)];
}

/// Lot 1, F1 + Studio: filters, a multi-metric chart, records per exercise, trophies.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({
    super.key,
    required this.store,
    this.thresholds,
    this.exportCsv,
  });

  final HistoryStore store;

  /// Writes the CSV and returns where it went; null hides the export button.
  final Future<String> Function(String csv)? exportCsv;

  /// Needed for the trophies (their limits); null hides the gallery.
  final Thresholds? thresholds;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  String _exercise = 'squat';
  HistoryMetric _metric = HistoryMetric.reps;
  List<HistoryEntry>? _entries;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final e = await widget.store.load();
    if (mounted) setState(() => _entries = e);
  }

  /// Removes at once, with "Annuler" in the message to put it back.
  Future<void> _remove(HistoryEntry e) async {
    final store = widget.store as EditableHistoryStore;
    final messenger = ScaffoldMessenger.of(context);
    if (!await store.remove(e)) return;
    await _reload();
    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Séance supprimée : records et trophées recalculés.',
        ),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () async {
            await store.add(e);
            await _reload();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _entries;
    final mine = all == null
        ? const <HistoryEntry>[]
        : (all
              .where((e) => _exercise == 'all' || e.exercise == _exercise)
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date)));
    final text = Theme.of(context).textTheme;
    String two(int n) => n.toString().padLeft(2, '0');
    String day(DateTime d) =>
        '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
    final series = metricSeries(mine, _metric);
    final t = widget.thresholds;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique'),
        actions: [
          if (widget.exportCsv != null && (all?.isNotEmpty ?? false))
            IconButton(
              tooltip: 'Exporter l’historique (CSV)',
              icon: const Icon(Icons.file_download_outlined),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final where = await widget.exportCsv!(historyCsv(all!));
                  messenger.showSnackBar(
                    SnackBar(content: Text('Historique exporté : $where')),
                  );
                } on Object catch (e) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Export impossible : $e')),
                  );
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: 'all', label: Text('Tous')),
              for (final e in exerciseLabels.entries)
                ButtonSegment(
                  value: e.key,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(e.value, softWrap: false),
                  ),
                ),
            ],
            selected: {_exercise},
            onSelectionChanged: (s) => setState(() => _exercise = s.first),
          ),
          const SizedBox(height: 16),
          if (all == null)
            const Center(child: CircularProgressIndicator())
          else if (mine.isEmpty)
            const EmptyState(
              icon: Icons.insights_outlined,
              text: 'Aucune séance enregistrée pour cet exercice.',
            )
          else ...[
            WeekCard(comparison: WeekComparison.of(mine, DateTime.now())),
            const SizedBox(height: 16),
            Text('Records', style: text.titleMedium),
            const SizedBox(height: 8),
            for (final exercise in [
              for (final e in exerciseLabels.keys)
                if ((_exercise == 'all' || _exercise == e) &&
                    mine.any((x) => x.exercise == e))
                  e,
            ])
              RecordCard(
                exercise: exercise,
                entries: [
                  for (final e in mine)
                    if (e.exercise == exercise) e,
                ],
              ),
            if (t != null) ...[
              const SizedBox(height: 16),
              Text('Activité', style: text.titleMedium),
              const SizedBox(height: 8),
              ActivityCalendar(
                days: activityCalendar(
                  mine,
                  DateTime.now(),
                  t.value('history', 'calendar_weeks').round(),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text('Progression', style: text.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final m in HistoryMetric.values)
                  ChoiceChip(
                    label: Text(historyMetricLabels[m]!),
                    selected: _metric == m,
                    onSelected: (_) => setState(() => _metric = m),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (series.isEmpty)
              Text(
                '${historyMetricLabels[_metric]} non mesuré(e) sur ces séances.',
                style: const TextStyle(color: Studio.muted),
              )
            else
              SizedBox(
                key: const Key('history_chart'),
                height: 160,
                child: CustomPaint(
                  painter: ProgressChart(
                    series,
                    colour: switch (_metric) {
                      HistoryMetric.score => Studio.accent,
                      HistoryMetric.reps => Studio.info,
                      HistoryMetric.range => Studio.record,
                    },
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            if (t != null) ...[
              const SizedBox(height: 16),
              Text('Trophées', style: text.titleMedium),
              const SizedBox(height: 8),
              TrophyGallery(trophies: trophies(all, t)),
            ],
            const SizedBox(height: 16),
            Text('Séances', style: text.titleMedium),
            for (final e in mine.reversed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                trailing: widget.store is EditableHistoryStore
                    ? IconButton(
                        tooltip: 'Supprimer la séance',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _remove(e),
                      )
                    : null,
                title: Text(
                  '${day(e.date)} · '
                  '${_exercise == 'all' ? '${exerciseLabels[e.exercise] ?? e.exercise} · ' : ''}'
                  '${e.counted} répétitions'
                  '${e.setCounts.length > 1 ? ' (${e.setCounts.join('+')})' : ''}'
                  '${e.strict ? ' · strict' : ''}',
                ),
                subtitle: Text(
                  [
                    if (e.meanScore != null) 'score ${e.meanScore!.round()}',
                    if (e.meanRangeDeg != null)
                      'amplitude ${e.meanRangeDeg!.round()}°',
                    if (e.tempo != null) 'tempo ${e.tempo} s',
                    if (e.meanRegularity != null)
                      'régularité ${e.meanRegularity!.round()}',
                    if (e.bestJumpM != null)
                      'saut ${(e.bestJumpM! * 100).round()} cm',
                    if (e.mainError != null)
                      advice[e.mainError!] ?? e.mainError!,
                  ].join(' · '),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
