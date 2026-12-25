import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../coaching/rep_analysis.dart';
import '../core/ghost.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import '../session/advice.dart';
import '../session/review.dart';
import 'angle_curves.dart';
import 'review_analysis.dart';
import 'review_gap.dart';
import 'orientation_scope.dart';
import 'skeleton_painter.dart';
import 'theme.dart';
import 'wide_layout.dart';

/// Lot 2, F6: one repetition replayed in a loop, optionally with the best one as a ghost.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.clip,
    required this.title,
    required this.thresholds,
    required this.exercise,
    this.reference,
  });

  final ReviewClip clip;
  final String title, exercise;
  final Thresholds thresholds;

  /// Drawn over [clip] at the same phase (blue ghost); null for none.
  final ReviewClip? reference;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  late final List<List<Pt?>?> _ghost;

  /// Side by side and curves: the reference image at the same share of the movement. (At the
  /// same angle, like the ghost, the two angles would be equal by construction.)
  late final List<int?> _phase;

  /// E4: speeds and shoulder paths; shift of the shoulders at the same bend.
  late final RepProfile _profile;
  RepProfile? _refProfile;
  List<int?>? _sameBend;
  List<PathPoint?>? _shifts;
  int? _widest;

  /// Counting angle per inspected image, and the reference's at the same phase.
  late final List<double?> _angles, _refAngles;
  bool _sideBySide = false;
  int _i = 0;
  double _speed = 1;
  Timer? _timer;
  bool _playing = true;
  bool _showGhost = true;

  final _orientation = OrientationScope();

  @override
  void initState() {
    super.initState();
    final reference = widget.reference;
    _ghost = reference == null
        ? [for (final _ in widget.clip.frames) null]
        : ghostTrack(
            widget.clip,
            reference,
            widget.thresholds,
            widget.exercise,
          );
    _profile = analyse(widget.clip.frames, widget.exercise, widget.thresholds);
    if (reference == null) {
      _phase = [for (final _ in widget.clip.frames) null];
    } else {
      final other = analyse(
        reference.frames,
        widget.exercise,
        widget.thresholds,
      );
      final bend = phaseTrack(
        widget.clip,
        reference,
        widget.thresholds,
        widget.exercise,
      );
      final r = compare(_profile, other, bend);
      _phase = align(_profile, other);
      _refProfile = other;
      _sameBend = bend;
      _shifts = r.shifts;
      _widest = r.widest;
    }
    final vmin = widget.thresholds.visibilityMin;
    _angles = [
      for (final f in widget.clip.frames) liveAngle(f, widget.exercise, vmin),
    ];
    _refAngles = [
      for (final j in _phase)
        j == null || reference == null
            ? null
            : liveAngle(reference.frames[j], widget.exercise, vmin),
    ];
    _next();
  }

  void _jump(int image) => setState(() {
    _playing = false;
    _timer?.cancel();
    _i = image;
  });

  /// Pauses and moves one image back or forward (wrapping around).
  void _step(int direction) {
    final n = widget.clip.frames.length;
    setState(() {
      _playing = false;
      _timer?.cancel();
      _i = (_i + direction) % n;
      if (_i < 0) _i += n;
    });
  }

  Widget _panel(PoseFrame frame, String? label, {List<Pt?>? ghost}) => Column(
    children: [
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: frame.width / frame.height,
            child: ColoredBox(
              color: Colors.black,
              child: CustomPaint(
                painter: SkeletonPainter(
                  frame,
                  widget.thresholds.visibilityMin,
                  ghost: ghost,
                ),
              ),
            ),
          ),
        ),
      ),
      if (label != null) ...[
        const SizedBox(height: 4),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Studio.muted, fontSize: 13),
        ),
      ],
    ],
  );

  /// Live gap between the inspected image and the reference at the same phase.
  Widget _gapGauge(PoseFrame frame) {
    final reference = widget.reference;
    final j = _phase[_i];
    final vmin = widget.thresholds.visibilityMin;
    final live = liveAngle(frame, widget.exercise, vmin);
    final ref = reference == null || j == null
        ? null
        : liveAngle(reference.frames[j], widget.exercise, vmin);
    if (live == null || ref == null) {
      return const Text(
        'Écart non mesurable sur cette image',
        style: TextStyle(color: Studio.muted),
      );
    }
    final gap = live - ref;
    final warn = widget.thresholds.value('review', 'gap_warn_deg');
    final band = gapBand(
      gap,
      widget.thresholds.value('review', 'gap_ok_deg'),
      warn,
    );
    final colour = [Studio.good, Studio.warn, Studio.bad][band];
    final share = (gap.abs() / (2 * warn)).clamp(0.0, 1.0);
    return Semantics(
      label: 'Écart ${gap.round()} degrés',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Écart en direct : ${gap >= 0 ? '+' : '−'}${gap.abs().round()}° '
            '(${live.round()}° contre ${ref.round()}°)',
            style: TextStyle(color: colour, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FractionallySizedBox(
                        widthFactor: gap < 0 ? share : 0,
                        child: ColoredBox(color: colour),
                      ),
                    ),
                  ),
                  Container(width: 2, color: Studio.text),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: gap > 0 ? share : 0,
                        child: ColoredBox(color: colour),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Waits the real time between two images (divided by the speed), then shows the next one.
  void _next() {
    if (!_playing) return;
    final frames = widget.clip.frames;
    final last = _i == frames.length - 1;
    final wait = last ? 600000 : frames[_i + 1].t - frames[_i].t;
    _timer = Timer(Duration(microseconds: (wait / _speed).round()), () {
      if (!mounted) return;
      setState(() => _i = last ? 0 : _i + 1);
      _next();
    });
  }

  /// Against the reference at the same share of the movement: at the same bend, where the
  /// ghost is drawn, the two angles would be equal by construction.
  String _gapText() {
    final live = _angles[_i], ref = _refAngles[_i];
    if (live == null) return 'Angle non visible sur cette image';
    if (ref == null) return 'Angle ${live.round()}°';
    final gap = (live - ref).round();
    return 'Angle ${live.round()}° · écart à la meilleure '
        '${gap >= 0 ? '+' : '−'}${gap.abs()}°';
  }

  @override
  void dispose() {
    _orientation.release();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rep = widget.clip.rep;
    final frame = widget.clip.frames[_i];
    final tempo = rep.tempo;
    final path = rep.paths?.shoulder?.ratio;
    final wide = isLandscape(context);
    final picture = _sideBySide && widget.reference != null
        ? Row(
            key: const Key('side_by_side'),
            children: [
              Expanded(
                child: _panel(
                  widget.reference!.frames[_phase[_i] ?? 0],
                  'Référence n°${widget.reference!.index + 1}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _panel(frame, 'Inspectée n°${widget.clip.index + 1}'),
              ),
            ],
          )
        : _panel(frame, null, ghost: _showGhost ? _ghost[_i] : null);
    // Its own scroll position: the bilan's list may be scrolled down when this opens.
    // Built whole: a jump from the chips must also move the charts below the fold.
    final list = SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.reference != null) ...[
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Superposé')),
                ButtonSegment(value: true, label: Text('Côte à côte')),
              ],
              selected: {_sideBySide},
              onSelectionChanged: (s) => setState(() => _sideBySide = s.first),
            ),
            const SizedBox(height: 8),
          ],
          if (!wide) SizedBox(height: 300, child: picture),
          Row(
            children: [
              IconButton(
                tooltip: 'Image précédente',
                onPressed: () => _step(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              IconButton(
                tooltip: _playing ? 'Pause' : 'Lecture',
                iconSize: 32,
                icon: Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                onPressed: () => setState(() {
                  _playing = !_playing;
                  _timer?.cancel();
                  _next();
                }),
              ),
              Expanded(
                child: Slider(
                  value: _i.toDouble(),
                  max: (widget.clip.frames.length - 1).toDouble(),
                  label:
                      '${((frame.t - widget.clip.frames.first.t) / 1e6).toStringAsFixed(2)} s',
                  divisions: widget.clip.frames.length > 1
                      ? widget.clip.frames.length - 1
                      : null,
                  onChanged: (v) => setState(() {
                    _playing = false;
                    _timer?.cancel();
                    _i = v.round();
                  }),
                ),
              ),
              IconButton(
                tooltip: 'Image suivante',
                onPressed: () => _step(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final (label, image) in keyMoments(
                _profile,
                widest: _widest,
              ))
                ChoiceChip(
                  label: Text(label),
                  selected: _i == image,
                  showCheckmark: false,
                  onSelected: (_) => _jump(image),
                ),
            ],
          ),
          Text(
            'Image ${_i + 1} / ${widget.clip.frames.length} · '
            '${((frame.t - widget.clip.frames.first.t) / 1e6).toStringAsFixed(2)} s',
            textAlign: TextAlign.center,
            style: const TextStyle(fontFeatures: Studio.tabular),
          ),
          if (_sideBySide && widget.reference != null) ...[
            const SizedBox(height: 8),
            _gapGauge(frame),
          ],
          if (_angles.whereType<double>().length > 1) ...[
            const SizedBox(height: 8),
            Semantics(
              label: widget.reference == null
                  ? 'Courbe de l’angle de cette répétition'
                  : 'Courbes de l’angle : cette répétition et la référence, '
                        'au même avancement',
              excludeSemantics: true,
              child: SizedBox(
                key: const Key('angle_curves'),
                height: 90,
                child: CustomPaint(
                  painter: AngleCurves(
                    inspected: _angles,
                    reference: _refAngles,
                    cursor: _i,
                    target: widget.thresholds.value(
                      widget.exercise,
                      'angle_down',
                    ),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Text(
              widget.reference == null
                  ? 'Trait plein : angle · pointillés verts : cible'
                  : 'Trait épais : cette répétition · trait bleu : référence au même '
                        'avancement · pointillés verts : cible',
              style: const TextStyle(color: Studio.muted, fontSize: 12),
            ),
          ],
          if (widget.reference != null && !_sideBySide)
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  label: const Text('Fantôme'),
                  selected: _showGhost,
                  onSelected: (v) => setState(() => _showGhost = v),
                ),
                Text(_gapText()),
              ],
            ),
          const SizedBox(height: 8),
          SegmentedButton<double>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 1, label: Text('1×')),
              ButtonSegment(value: 0.5, label: Text('Ralenti ×0,5')),
              ButtonSegment(value: 0.25, label: Text('0,25×')),
            ],
            selected: {_speed},
            onSelectionChanged: (s) => setState(() => _speed = s.first),
          ),
          const SizedBox(height: 12),
          ReviewAnalysis(
            profile: _profile,
            reference: _refProfile,
            pairs: _sameBend,
            aligned: _phase,
            shifts: _shifts,
            cursor: _i,
          ),
          const SizedBox(height: 12),
          Text(
            'Tentative n°${widget.clip.index + 1} · '
            '${rep.counted ? 'comptée' : 'non comptée'}'
            '${rep.quality == null ? '' : ' · régularité ${rep.quality!.score.round()}'}',
          ),
          if (tempo != null)
            Text(
              'Amplitude ${tempo.rangeDeg.round()}° · tempo ${tempo.notation} s',
            ),
          if (path != null)
            Text('Trajet des épaules ${path.toStringAsFixed(2)}'),
          for (final code in rep.errors)
            Text(
              advice[code] ?? code,
              style: const TextStyle(color: Colors.orangeAccent),
            ),
          if (widget.reference != null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'En bleu : votre meilleure répétition, à la même phase du mouvement.',
                style: TextStyle(color: Colors.lightBlueAccent),
              ),
            ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: wide
          ? SafeArea(
              child: SplitView(
                picture: Padding(
                  padding: const EdgeInsets.all(12),
                  child: picture,
                ),
                panel: list,
              ),
            )
          : list,
    );
  }
}
