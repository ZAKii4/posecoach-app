import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../camera/pose_camera.dart';
import '../coaching/chair_stand.dart';
import '../coaching/mobility.dart';
import '../coaching/rep_counter.dart';
import '../core/features.dart';
import '../core/thresholds.dart';
import '../platform/keep_awake.dart';
import '../platform/voice.dart';
import '../session/frame_source.dart';
import '../session/test_results.dart';
import 'camera_screen.dart';
import 'skeleton_painter.dart';
import 'wide_layout.dart';

/// Lot 3, F9: the two performance tests.
enum PerformanceTest { chairStand, mobility }

const performanceTestLabels = {
  PerformanceTest.chairStand: 'Test assis-debout (30 s)',
  PerformanceTest.mobility: 'Test de mobilité (squat profond)',
};

/// Countdown, then the test on the skeleton; the clock is the images' own time.
class PerformanceTestScreen extends StatefulWidget {
  const PerformanceTestScreen({
    super.key,
    required this.test,
    required this.thresholds,
    required this.source,
    this.voice = const SilentVoice(),
    this.results,
  });

  /// E5: where finished tests are kept; null: nothing is saved.
  final TestResultStore? results;

  final PerformanceTest test;
  final Thresholds thresholds;
  final FrameSource source;
  final Voice voice;

  @override
  State<PerformanceTestScreen> createState() => _PerformanceTestScreenState();
}

class _PerformanceTestScreenState extends State<PerformanceTestScreen>
    with CameraScreen {
  @override
  FrameSource get cameraSource => widget.source;

  late final FeatureExtractor _extractor;
  late final ChairStandTest _chair;
  late final RepCounter _counter;
  final _mobility = MobilityMonitor();
  StreamSubscription<PoseSample>? _subscription;
  PoseSample? _sample;
  int? _firstT, _now;
  bool _started = false, _done = false;
  double? _knee;
  String? _saved;
  bool _complete = false;

  int get _countdownUs =>
      (widget.thresholds.value('chair_stand', 'countdown_s') * 1e6).round();
  int get _mobilityReps =>
      widget.thresholds.value('chair_stand', 'mobility_reps').round();

  @override
  void initState() {
    super.initState();
    keepAwake(true);
    _extractor = FeatureExtractor(widget.thresholds.visibilityMin);
    _chair = ChairStandTest(widget.thresholds);
    _counter = RepCounter(widget.thresholds);
    _subscription = widget.source.samples.listen(
      _onSample,
      onDone: _end,
      onError: reportCameraError,
    );
    startCamera();
  }

  void _onSample(PoseSample sample) {
    if (!mounted || _done) return;
    final t = sample.t;
    _firstT ??= t;
    _now = t;
    final frame = sample.frame;
    final features = frame == null
        ? Features(t, const {}, const {}, const {})
        : _extractor.process(frame);
    _knee = countingAngle(features, 'knee');
    if (t - _firstT! >= _countdownUs) {
      if (!_started) {
        _started = true;
        lockOrientation();
        _extractor.reset(); // the scale of this place, not of the phone being put down
        widget.voice.speak('Partez !');
      }
      if (widget.test == PerformanceTest.chairStand) {
        _chair.update(features);
        if (_chair.result().finished) _end();
      } else if (frame != null) {
        final event = _counter.update(features, 'squat');
        if (event != null) {
          _mobility.update(event.features);
          if (_mobility.count >= _mobilityReps) _end();
        }
      }
    }
    setState(() => _sample = sample);
  }

  void _end() {
    if (_done || !mounted) return;
    // Asked before `finish`, which closes an interrupted test too.
    _complete = _chair.result().finished;
    _chair.finish();
    widget.voice.speak('Stop ! Test terminé.');
    setState(() => _done = true);
    _keep();
    _subscription?.cancel();
    widget.source.stop();
  }

  /// Saves a finished test and says how it compares with the previous one.
  Future<void> _keep() async {
    final store = widget.results;
    if (store == null) return;
    final chair = widget.test == PerformanceTest.chairStand;
    final now = DateTime.now();
    final result = chair
        ? (_complete ? TestResult.ofChairStand(_chair.result(), now) : null)
        : TestResult.ofMobility(_mobility.best, now);
    String said;
    if (result == null) {
      said = chair
          ? 'Test interrompu avant la fin : résultat non enregistré.'
          : 'Rien à enregistrer.';
    } else {
      try {
        final past = [
          for (final r in await store.load())
            if (r.isChairStand == chair) r,
        ];
        await store.add(result);
        final metric = chair ? TestMetric.stands : TestMetric.knee;
        said =
            'Résultat enregistré. '
            '${changeText(testSeries([...past, result], metric), metric, widget.thresholds.value('chair_stand', 'mobility_stable_deg'))}';
      } on Object {
        said = 'Le résultat n’a pas pu être enregistré.';
      }
    }
    if (mounted) setState(() => _saved = said);
  }

  @override
  void dispose() {
    keepAwake(false);
    widget.voice.stop();
    _subscription?.cancel();
    widget.source.stop();
    super.dispose();
  }

  String _status() {
    final first = _firstT, now = _now;
    if (first == null || now == null) {
      return 'Placez-vous de profil, le corps entier dans l’image.';
    }
    final wait = (_countdownUs - (now - first)) / 1e6;
    if (wait > 0) return 'Départ dans ${wait.ceil()} s';
    if (widget.test == PerformanceTest.chairStand) {
      final r = _chair.result();
      final left =
          widget.thresholds.value('chair_stand', 'duration_s') - r.elapsedS;
      return '${r.stands} levers · ${left.clamp(0, 999).ceil()} s';
    }
    return 'Squats profonds lents : ${_mobility.count} / $_mobilityReps';
  }

  List<Widget> _results(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    if (widget.test == PerformanceTest.chairStand) {
      final r = _chair.result();
      return [
        Text(
          '${r.stands} levers en ${r.elapsedS.toStringAsFixed(0)} s',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (r.armsUsed)
          const Text(
            'Les bras ont servi (poignets loin de la poitrine) : selon le protocole, le score est 0.',
            style: TextStyle(color: Colors.orangeAccent),
          ),
        const SizedBox(height: 8),
        Text(
          'Repères CDC (STEADI) : sous la moyenne si moins de…',
          style: style,
        ),
        for (final (age, men, women) in chairStandBelowAverage)
          Text('$age ans : hommes $men, femmes $women'),
        const Text(
          'Repère indicatif pour 60 ans et plus, pas un diagnostic.',
          style: TextStyle(color: Colors.white70),
        ),
      ];
    }
    final best = _mobility.best;
    if (best == null) return [const Text('Aucun squat mesuré.')];
    return [
      Text('Squat le plus profond', style: style),
      Text('Genou : ${best.knee.round()}° (plus petit = plus profond)'),
      if (best.shin case final shin?)
        Text(
          'Tibia : ${shin.round()}° par rapport à la verticale (souplesse de cheville)',
        ),
      if (best.trunk case final trunk?)
        Text('Buste : ${trunk.round()}° par rapport à la verticale'),
      const Text(
        'Comparez vos propres résultats d’une fois à l’autre : aucune norme n’est appliquée.',
        style: TextStyle(color: Colors.white70),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final picture = Center(
      child: cameraIssue != null
          ? cameraIssuePanel(cameraIssue!)
          : widget.source.preview(
              CustomPaint(
                painter: SkeletonPainter(
                  _sample?.frame,
                  widget.thresholds.visibilityMin,
                  mirror: cameraMirrored,
                ),
              ),
            ),
    );
    final panel = SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: _done
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._results(context),
                if (_saved case final saved?) ...[
                  const SizedBox(height: 12),
                  Text(
                    saved,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ],
            )
          : Column(
              children: [
                Text(
                  cameraIssue?.title ?? _status(),
                  style: Theme.of(context).textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                if (_knee case final k?) Text('Genou : ${k.round()}°'),
                Text(
                  widget.test == PerformanceTest.chairStand
                      ? 'Assis au milieu de la chaise, bras croisés sur la poitrine. Levez-vous complètement et rasseyez-vous le plus de fois possible.'
                      : 'Descendez le plus bas possible, lentement, talons au sol.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
    );
    final button = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FilledButton(
        onPressed: _done ? () => Navigator.of(context).pop() : _end,
        child: Text(_done ? 'Fermer' : 'Arrêter'),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(performanceTestLabels[widget.test]!),
        actions: [if (!_started) ?flipButton()],
      ),
      body: SafeArea(
        child: isLandscape(context)
            ? SplitView(
                picture: picture,
                panel: Column(
                  children: [
                    Expanded(child: Center(child: panel)),
                    button,
                  ],
                ),
              )
            : Column(
                children: [
                  Expanded(child: picture),
                  // Loose: with large text the panel scrolls instead of pushing the
                  // button off the screen; the preview keeps at least half the height.
                  Flexible(child: panel),
                  button,
                ],
              ),
      ),
    );
  }
}
