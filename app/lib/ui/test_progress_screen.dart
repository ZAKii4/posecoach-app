/// E5: the functional tests over time. Only one's own results are compared: no norm is
/// applied to the angles, and nothing here is a diagnosis.
library;

import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../session/test_results.dart';
import 'history_screen.dart' show ProgressChart;
import 'studio_widgets.dart';
import 'theme.dart';

class TestProgressScreen extends StatefulWidget {
  const TestProgressScreen({
    super.key,
    required this.store,
    required this.thresholds,
  });

  final TestResultStore store;
  final Thresholds thresholds;

  @override
  State<TestProgressScreen> createState() => _TestProgressScreenState();
}

class _TestProgressScreenState extends State<TestProgressScreen> {
  List<TestResult>? _results;
  TestMetric _angle = TestMetric.knee;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final r = await widget.store.load();
    if (mounted) setState(() => _results = r);
  }

  /// Removes at once, with "Annuler" in the message to put it back.
  Future<void> _remove(TestResult r) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await widget.store.remove(r)) return;
    await _reload();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Résultat supprimé.'),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () async {
            await widget.store.add(r);
            await _reload();
          },
        ),
      ),
    );
  }

  static String _day(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Widget _trend(List<TestResult> all, TestMetric metric) {
    final series = testSeries(all, metric);
    if (series.isEmpty) {
      return Text(
        '${metric.label} : non mesuré.',
        style: const TextStyle(color: Studio.muted),
      );
    }
    final last = series.last;
    final change = changeText(
      series,
      metric,
      widget.thresholds.value('chair_stand', 'mobility_stable_deg'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${last.$2.round()}${metric.unit}',
          style: Studio.counter.copyWith(fontSize: 48),
        ),
        Text(change),
        const SizedBox(height: 8),
        Semantics(
          label:
              '${metric.label} : ${series.length} mesures, de '
              '${series.first.$2.round()} à ${last.$2.round()}${metric.unit}',
          excludeSemantics: true,
          child: SizedBox(
            key: Key('trend_${metric.name}'),
            height: 120,
            child: CustomPaint(
              painter: ProgressChart(
                [for (final (_, v) in series) v],
                colour: metric == TestMetric.stands
                    ? Studio.accent
                    : Studio.info,
              ),
            ),
          ),
        ),
        Text(
          series.length == 1
              ? _day(last.$1)
              : 'Du ${_day(series.first.$1)} au ${_day(last.$1)}',
          style: const TextStyle(color: Studio.muted, fontSize: 12),
        ),
      ],
    );
  }

  Widget _section(
    String title,
    String none,
    List<TestResult> all,
    Widget body,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: StudioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (all.isEmpty)
            Text(none, style: const TextStyle(color: Studio.muted))
          else
            body,
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final results = _results;
    final chair = [...?results?.where((r) => r.isChairStand)];
    final squat = [...?results?.where((r) => !r.isChairStand)];
    final newest = [...?results]..sort((a, b) => b.date.compareTo(a.date));
    return Scaffold(
      appBar: AppBar(title: const Text('Suivi des tests')),
      body: results == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _section(
                  'Assis-debout (30 s)',
                  'Aucun test terminé pour l’instant.',
                  chair,
                  _trend(chair, TestMetric.stands),
                ),
                _section(
                  'Mobilité (squat profond)',
                  'Aucun squat mesuré pour l’instant.',
                  squat,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final m in const [
                            TestMetric.knee,
                            TestMetric.shin,
                            TestMetric.trunk,
                          ])
                            ChoiceChip(
                              label: Text(m.label),
                              selected: _angle == m,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _angle = m),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _trend(squat, _angle),
                    ],
                  ),
                ),
                if (newest.isNotEmpty)
                  Text(
                    'Résultats',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                for (final r in newest)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${_day(r.date)} · '
                      '${r.isChairStand ? '${r.score} levers' : 'genou ${r.knee!.round()}°'}',
                    ),
                    subtitle: Text(
                      r.isChairStand
                          ? r.armsUsed
                                ? 'Assis-debout · les bras ont servi : score 0'
                                : 'Assis-debout'
                          : [
                              'Mobilité',
                              if (r.shin case final v?) 'tibia ${v.round()}°',
                              if (r.trunk case final v?) 'buste ${v.round()}°',
                            ].join(' · '),
                    ),
                    trailing: IconButton(
                      tooltip: 'Supprimer le résultat',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => _remove(r),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Refaites le test dans les mêmes conditions : même chaise, même '
                  'distance, téléphone de profil. Suivi personnel, pas un diagnostic.',
                  style: TextStyle(color: Studio.muted, fontSize: 12),
                ),
              ],
            ),
    );
  }
}
