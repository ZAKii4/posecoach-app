/// E6 "Comprendre la détection": simulated scenes through the real detector, image by image,
/// with its state and the two measures it decides on.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../fall/fall_detector.dart';
import '../fall/fall_scenes.dart';
import 'orientation_scope.dart';
import 'skeleton_painter.dart';
import 'studio_widgets.dart';
import 'theme.dart';
import 'wide_layout.dart';

const _stages = [
  (FallState.normal, 'Normal', Icons.shield_rounded),
  (FallState.impact, 'Impact', Icons.south_rounded),
  (FallState.confirming, 'Confirmation', Icons.hourglass_bottom_rounded),
  (FallState.alert, 'Alerte', Icons.campaign_rounded),
];

Color stateColour(FallState state) => switch (state) {
  FallState.normal || FallState.cancelled => Studio.good,
  FallState.impact || FallState.confirming => Studio.warn,
  FallState.alert => Studio.bad,
};

String _one(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// Why the detector is in this state, with the numbers of this image.
String explainStep(FallStep step, Thresholds thresholds) {
  final r = step.reading;
  if (r == null) return 'Personne non visible sur cette image.';
  final limit = _one(thresholds.value('fall', 'hip_vy_min'));
  final wait = _one(thresholds.value('fall', 'confirm_s'));
  return switch (step.state) {
    FallState.normal when r.lying =>
      'Corps allongé, mais sans impact avant : rien à signaler.',
    FallState.normal =>
      'Le bassin descend à moins de $limit tronc par seconde : rien à signaler.',
    FallState.impact =>
      'Le bassin a dépassé $limit tronc par seconde : impact possible. '
          'Le corps va-t-il finir allongé ?',
    FallState.confirming =>
      'Corps allongé après un impact. Immobile depuis ${_one(r.stillS ?? 0)} s '
          'sur $wait s.',
    FallState.alert => 'Immobile $wait s après un impact : l’alerte part.',
    FallState.cancelled => 'La personne s’est redressée : alerte annulée.',
  };
}

class FallLabScreen extends StatefulWidget {
  const FallLabScreen({super.key, required this.thresholds});

  final Thresholds thresholds;

  @override
  State<FallLabScreen> createState() => _FallLabScreenState();
}

class _FallLabScreenState extends State<FallLabScreen> {
  final _orientation = OrientationScope();
  int _scene = 0, _i = 0;
  late List<FallStep> _steps;
  bool _playing = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _steps = playScene(FallScene.all[_scene], widget.thresholds);
    _next();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _orientation.release();
    super.dispose();
  }

  void _choose(int scene) {
    _timer?.cancel();
    setState(() {
      _scene = scene;
      _steps = playScene(FallScene.all[scene], widget.thresholds);
      _i = 0;
      _playing = true;
    });
    _next();
  }

  /// One image after the other in real time, then stops on the last one.
  void _next() {
    if (!_playing) return;
    if (_i >= _steps.length - 1) {
      setState(() => _playing = false);
      return;
    }
    _timer = Timer(
      Duration(microseconds: _steps[_i + 1].frame.t - _steps[_i].frame.t),
      () {
        if (!mounted) return;
        setState(() => _i++);
        _next();
      },
    );
  }

  void _toggle() {
    _timer?.cancel();
    setState(() {
      if (!_playing && _i >= _steps.length - 1) _i = 0;
      _playing = !_playing;
    });
    _next();
  }

  @override
  Widget build(BuildContext context) {
    final step = _steps[_i];
    final colour = stateColour(step.state);
    final speed = step.reading?.speed, trunk = step.reading?.trunk;
    var peak = 0.0;
    for (var i = 0; i <= _i; i++) {
      peak = math.max(peak, _steps[i].reading?.speed ?? 0);
    }
    final limit = widget.thresholds.value('fall', 'hip_vy_min');
    final flat = 90 - widget.thresholds.value('fall', 'trunk_horizontal_max');

    final picture = Center(
      child: AspectRatio(
        aspectRatio: sceneWidth / sceneHeight,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Studio.cardRadius),
          child: ColoredBox(
            color: Studio.surfaceDeep,
            child: Semantics(
              label: 'Silhouette simulée : ${FallScene.all[_scene].title}',
              child: CustomPaint(
                painter: SkeletonPainter(
                  step.frame,
                  widget.thresholds.visibilityMin,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    final scenes = Wrap(
      spacing: 8,
      children: [
        for (final (i, s) in FallScene.all.indexed)
          ChoiceChip(
            label: Text(s.title),
            selected: i == _scene,
            showCheckmark: false,
            onSelected: (_) => _choose(i),
          ),
      ],
    );
    final transport = Row(
      children: [
        IconButton(
          tooltip: _playing ? 'Pause' : 'Lecture',
          onPressed: _toggle,
          icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        Expanded(
          child: Column(
            children: [
              // Same margins as the slider's track: the colours sit above its times.
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: SizedBox(
                  height: 8,
                  width: double.infinity,
                  child: CustomPaint(painter: StateBand(_steps)),
                ),
              ),
              Slider(
                value: _i.toDouble(),
                max: (_steps.length - 1).toDouble(),
                semanticFormatterCallback: (v) =>
                    '${_one(_steps[v.round()].frame.t / 1e6)} secondes',
                onChanged: (v) => setState(() {
                  _timer?.cancel();
                  _playing = false;
                  _i = v.round();
                }),
              ),
            ],
          ),
        ),
      ],
    );
    final details = <Widget>[
      _Stages(state: step.state),
      const SizedBox(height: 12),
      StudioCard(
        tone: step.state == FallState.normal
            ? StudioTone.neutral
            : step.state == FallState.cancelled
            ? StudioTone.success
            : StudioTone.warn,
        child: Text(
          explainStep(step, widget.thresholds),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: step.state == FallState.normal ? Studio.text : colour,
          ),
        ),
      ),
      const SizedBox(height: 12),
      _Gauge(
        name: 'Vitesse du bassin vers le bas',
        value: speed == null ? null : math.max(speed, 0),
        text: speed == null ? '–' : '${_one(math.max(speed, 0))} tronc/s',
        limit: limit,
        max: 2 * limit,
        peak: peak,
        note: 'Seuil ${_one(limit)} · maximum atteint ${_one(peak)}',
      ),
      const SizedBox(height: 12),
      _Gauge(
        name: 'Inclinaison du tronc',
        value: trunk,
        text: trunk == null ? '–' : '${trunk.round()}°',
        limit: flat,
        max: 90,
        note: '0° debout · 90° à l’horizontale · seuil ${flat.round()}°',
      ),
      const SizedBox(height: 12),
      StudioCard(child: Text(FallScene.all[_scene].lesson)),
      const SizedBox(height: 8),
      const Text(
        'Scènes simulées, analysées par le même détecteur que la surveillance. '
        'Dans la réalité, une chute lente ou cachée par un meuble peut lui échapper.',
        style: TextStyle(color: Studio.muted, fontSize: 12),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Comprendre la détection')),
      body: SafeArea(
        child: isLandscape(context)
            ? SplitView(
                picture: Column(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: picture,
                      ),
                    ),
                    transport,
                  ],
                ),
                panel: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [scenes, const SizedBox(height: 8), ...details],
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  scenes,
                  const SizedBox(height: 8),
                  SizedBox(height: 220, child: picture),
                  transport,
                  ...details,
                ],
              ),
      ),
    );
  }
}

/// The four states of the automaton, the current one lit.
class _Stages extends StatelessWidget {
  const _Stages({required this.state});
  final FallState state;

  @override
  Widget build(BuildContext context) {
    final now = state == FallState.cancelled ? FallState.normal : state;
    // One line when it fits; large texts wrap instead of shrinking.
    final big = MediaQuery.textScalerOf(context).scale(10) > 12;
    final children = <Widget>[
      for (final (i, (s, label, icon)) in _stages.indexed) ...[
        if (i > 0)
          const Icon(
            Icons.chevron_right_rounded,
            size: 14,
            color: Studio.muted,
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: s == now ? stateColour(s) : Studio.surface,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: s == now ? Colors.black : Studio.muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: s == now ? Colors.black : Studio.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ];
    return Semantics(
      label: 'État du détecteur : ${_stages.firstWhere((s) => s.$1 == now).$2}',
      excludeSemantics: true,
      child: big
          ? Wrap(spacing: 4, runSpacing: 6, children: children)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(spacing: 4, children: children),
            ),
    );
  }
}

/// A measure against its threshold (white tick); amber once past it.
class _Gauge extends StatelessWidget {
  const _Gauge({
    required this.name,
    required this.value,
    required this.text,
    required this.limit,
    required this.max,
    required this.note,
    this.peak,
  });

  final String name, text, note;
  final double? value, peak;
  final double limit, max;

  @override
  Widget build(BuildContext context) {
    final past = (value ?? 0) >= limit;
    return Semantics(
      label: '$name : $text. $note',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                text,
                style: TextStyle(
                  color: past ? Studio.warn : Studio.good,
                  fontWeight: FontWeight.w800,
                  fontFeatures: Studio.tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 14,
            child: CustomPaint(
              painter: _GaugePainter(
                share: ((value ?? 0) / max).clamp(0, 1),
                limit: limit / max,
                peak: peak == null ? null : (peak! / max).clamp(0, 1),
                colour: past ? Studio.warn : Studio.good,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(note, style: const TextStyle(color: Studio.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({
    required this.share,
    required this.limit,
    required this.colour,
    this.peak,
  });

  final double share, limit;
  final double? peak;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Studio.surfaceHigh;
    void bar(double to) => canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        3,
        size.width * to,
        size.height - 3,
        const Radius.circular(4),
      ),
      paint,
    );
    bar(1);
    if (peak case final p?) {
      paint.color = colour.withValues(alpha: 0.3);
      bar(p);
    }
    paint.color = colour;
    bar(share);
    paint.color = Studio.text;
    canvas.drawRect(
      Rect.fromLTWH(size.width * limit - 1, 0, 2, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.share != share || old.peak != peak || old.colour != colour;
}

/// The state at each instant of the scene, as a coloured band.
class StateBand extends CustomPainter {
  const StateBand(this.steps);
  final List<FallStep> steps;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    var from = 0;
    for (var i = 1; i <= steps.length; i++) {
      if (i < steps.length && steps[i].state == steps[from].state) continue;
      paint.color = stateColour(steps[from].state);
      canvas.drawRect(
        Rect.fromLTRB(
          size.width * from / steps.length,
          0,
          size.width * i / steps.length,
          size.height,
        ),
        paint,
      );
      from = i;
    }
  }

  @override
  bool shouldRepaint(StateBand old) => !identical(old.steps, steps);
}
