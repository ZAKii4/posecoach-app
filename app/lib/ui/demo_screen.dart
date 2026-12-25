import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../coaching/demo.dart';
import '../coaching/rep_counter.dart';
import '../core/features.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import 'session_screen.dart' show exerciseLabels;
import 'overlay.dart';
import 'orientation_scope.dart';
import 'skeleton_painter.dart';
import 'theme.dart';
import 'wide_layout.dart';
import 'studio_widgets.dart';

/// Lot 2, F7: the movement to reproduce, seen from the side, with its targets.
class DemoScreen extends StatefulWidget {
  const DemoScreen({
    super.key,
    required this.exercise,
    required this.thresholds,
  });

  final String exercise;
  final Thresholds thresholds;

  @override
  State<DemoScreen> createState() => _DemoScreenState();
}

class _DemoScreenState extends State<DemoScreen> {
  late final List<PoseFrame> _frames;
  late final List<double?> _angles;
  int _i = 0;
  Timer? _timer;

  final _orientation = OrientationScope();

  @override
  void initState() {
    super.initState();
    _frames = demoFrames(widget.exercise, widget.thresholds);
    final extractor = FeatureExtractor(widget.thresholds.visibilityMin);
    final joint = widget.exercise == 'dips' ? 'elbow' : 'knee';
    _angles = [
      for (final f in _frames) countingAngle(extractor.process(f), joint),
    ];
    if (_frames.length > 1) {
      _timer = Timer.periodic(
        Duration(microseconds: _frames[1].t - _frames[0].t),
        (_) => setState(() => _i = (_i + 1) % _frames.length),
      );
    }
  }

  @override
  void dispose() {
    _orientation.release();
    _timer?.cancel();
    super.dispose();
  }

  List<String> _cues() {
    double v(String key) => widget.thresholds.value(widget.exercise, key);
    return switch (widget.exercise) {
      'squat' => [
        'Descendez jusqu’à ${v('angle_down').round()}° au genou ou plus bas.',
        'Gardez le buste penché de moins de ${v('trunk_max').round()}°.',
        'Remontez jusqu’à ${v('angle_up').round()}° (jambes presque tendues).',
      ],
      'dips' => [
        'Descendez jusqu’à ${v('angle_down').round()}° au coude ou plus bas.',
        'Tendez les bras en haut (${v('angle_up').round()}°).',
        'Buste penché de moins de ${v('trunk_max').round()}°.',
      ],
      _ => [
        'Descendez jusqu’à ${v('angle_down').round()}° au genou, puis sautez.',
        'Amortissez la réception : genoux sous ${v('landing_knee_min').round()}°.',
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    final label = exerciseLabels[widget.exercise] ?? widget.exercise;
    if (_frames.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(label)),
        body: const Center(
          child: Text('Pas de démonstration pour cet exercice.'),
        ),
      );
    }
    final frame = _frames[_i];
    final angle = _angles[_i];
    final reached =
        angle != null &&
        angle <= widget.thresholds.value(widget.exercise, 'angle_down');
    final picture = Center(
      child: AspectRatio(
        aspectRatio: frame.width / frame.height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(Studio.cardRadius),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Studio.surfaceHigh, Studio.surfaceDeep],
              ),
            ),
            child: CustomPaint(
              painter: SkeletonPainter(
                frame,
                widget.thresholds.visibilityMin,
                highlight: switch (jointArc(
                  frame,
                  widget.exercise,
                  widget.thresholds.visibilityMin,
                  1,
                  1,
                  1,
                )?.indices?.$2) {
                  final int joint => (
                    joint,
                    reached ? Studio.good : Studio.accent,
                  ),
                  null => null,
                },
              ),
            ),
          ),
        ),
      ),
    );
    final details = <Widget>[
      Text(
        '${widget.exercise == 'dips' ? 'Coude' : 'Genou'} : '
        '${angle == null ? '—' : '${angle.round()}°'}'
        '${reached ? ' · cible atteinte' : ''}',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          color: reached ? Studio.good : null,
          fontFeatures: Studio.tabular,
        ),
      ),
      const SizedBox(height: 12),
      StudioCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final cue in _cues())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.check_circle_outline_rounded,
                      size: 20,
                      color: Studio.accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(cue)),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.phone_iphone_rounded, size: 20, color: Studio.muted),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Placez le téléphone de profil, à environ 3 m, le corps '
              'entier dans l’image.',
              style: TextStyle(color: Studio.muted),
            ),
          ),
        ],
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text('Démonstration : $label')),
      body: isLandscape(context)
          ? SafeArea(
              child: SplitView(
                picture: Padding(
                  padding: const EdgeInsets.all(12),
                  child: picture,
                ),
                panel: ListView(
                  padding: const EdgeInsets.all(12),
                  children: details,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SizedBox(height: 320, child: picture),
                const SizedBox(height: 8),
                ...details,
              ],
            ),
    );
  }
}
