/// E4: the numbers behind a replayed repetition. Shoulder path against the reference, in
/// torso lengths, and angular speed, both with a cursor on the image shown.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../coaching/rep_analysis.dart';
import 'studio_widgets.dart';
import 'theme.dart';

/// The instants worth a jump: (label, image). [widest] only with a reference.
List<(String, int)> keyMoments(RepProfile profile, {int? widest}) => [
  ('Départ', 0),
  if (profile.bottom case final b?) ('Point bas', b),
  if (widest != null) ('Écart max', widest),
  ('Fin', profile.times.length - 1),
];

String _two(double v) => v.abs().toStringAsFixed(2).replaceAll('.', ',');

/// "Épaules : 0,12 à droite, 0,03 plus haut" (torso lengths; y points down).
String shiftText(PathPoint? shift) {
  if (shift == null) return 'Épaules ou appuis non visibles sur cette image';
  if (shiftLength(shift) < 0.005) return 'Épaules : même position';
  return 'Épaules : ${_two(shift.$1)} à ${shift.$1 >= 0 ? 'droite' : 'gauche'}, '
      '${_two(shift.$2)} plus ${shift.$2 >= 0 ? 'bas' : 'haut'}';
}

String speedText(double? speed) => speed == null
    ? 'Vitesse non mesurable sur cette image'
    : '${speed.abs().round()} °/s '
          '${speed < 0 ? 'en descendant' : 'en remontant'}';

class ReviewAnalysis extends StatelessWidget {
  const ReviewAnalysis({
    super.key,
    required this.profile,
    required this.cursor,
    this.reference,
    this.pairs,
    this.aligned,
    this.shifts,
  });

  final RepProfile profile;
  final int cursor;
  final RepProfile? reference;

  /// Reference image per image: at the same bend ([pairs]) and at the same share of the
  /// movement ([aligned]).
  final List<int?>? pairs, aligned;
  final List<PathPoint?>? shifts;

  @override
  Widget build(BuildContext context) {
    final speed = profile.speeds[cursor];
    final reference = this.reference;
    final down = profile.fastestDown, up = profile.fastestUp;
    const caption = TextStyle(color: Studio.muted, fontSize: 12);
    const title = TextStyle(fontWeight: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Trajet des épaules', style: title),
              const SizedBox(height: 8),
              Semantics(
                label: reference == null
                    ? 'Trajet des épaules pendant la répétition'
                    : 'Trajet des épaules, comparé à la référence. '
                          '${shiftText(shifts?[cursor])}',
                excludeSemantics: true,
                child: SizedBox(
                  key: const Key('path_compare'),
                  height: 170,
                  child: CustomPaint(
                    painter: PathCompare(
                      path: profile.path,
                      reference: reference?.path,
                      cursor: cursor,
                      referenceCursor: pairs?[cursor],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (reference != null)
                Text(
                  shiftText(shifts?[cursor]),
                  style: const TextStyle(fontFeatures: Studio.tabular),
                ),
              Text(
                reference == null
                    ? 'Par rapport aux appuis · trait blanc : une longueur de tronc ÷ 4'
                    : 'En longueurs de tronc, à la même flexion · en bleu : la référence '
                          '· trait blanc : 0,25',
                style: caption,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        StudioCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Vitesse de l’angle', style: title),
              const SizedBox(height: 8),
              Semantics(
                label: 'Vitesse de l’angle : ${speedText(speed)}',
                excludeSemantics: true,
                child: SizedBox(
                  key: const Key('speed_curve'),
                  height: 90,
                  child: CustomPaint(
                    painter: SpeedCurve(
                      speeds: profile.speeds,
                      reference: [
                        if (reference != null && aligned != null)
                          for (final j in aligned!)
                            j == null ? null : reference.speeds[j],
                      ],
                      cursor: cursor,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                speedText(speed),
                style: const TextStyle(fontFeatures: Studio.tabular),
              ),
              Text(
                down == null || up == null
                    ? 'Répétition trop courte pour mesurer la vitesse'
                    : 'Pointes : ${profile.speeds[down]!.abs().round()} °/s en descendant, '
                          '${profile.speeds[up]!.abs().round()} °/s en remontant',
                style: caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

final _stroke = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round;

/// Both paths at the same scale on x and y: a tilt on screen is a real tilt.
class PathCompare extends CustomPainter {
  PathCompare({
    required this.path,
    required this.cursor,
    this.reference,
    this.referenceCursor,
  });

  final List<PathPoint?> path;
  final List<PathPoint?>? reference;
  final int cursor;
  final int? referenceCursor;

  @override
  void paint(Canvas canvas, Size size) {
    var x0 = double.infinity, x1 = -x0, y0 = x0, y1 = -x0;
    for (final p in [...path, ...?reference]) {
      if (p == null) continue;
      x0 = math.min(x0, p.$1);
      x1 = math.max(x1, p.$1);
      y0 = math.min(y0, p.$2);
      y1 = math.max(y1, p.$2);
    }
    if (x0 > x1 || size.isEmpty) return;
    const pad = 12.0, unit = 0.25;
    final scale = math.min(
      (size.width - 2 * pad) / math.max(x1 - x0, unit),
      (size.height - 2 * pad) / math.max(y1 - y0, unit),
    );
    Offset at(PathPoint p) =>
        size.center(Offset.zero) +
        Offset(p.$1 - (x0 + x1) / 2, p.$2 - (y0 + y1) / 2) * scale;
    void draw(List<PathPoint?> points, Color colour, double width) {
      _stroke
        ..color = colour
        ..strokeWidth = width;
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        if (a != null && b != null) canvas.drawLine(at(a), at(b), _stroke);
      }
    }

    if (reference case final r?) draw(r, Studio.info, 2);
    draw(path, Studio.accent, 3);
    // Scale bar.
    _stroke
      ..color = Studio.text
      ..strokeWidth = 2;
    final foot = Offset(pad, size.height - 4);
    canvas.drawLine(foot, foot + Offset(unit * scale, 0), _stroke);

    final here = path[cursor];
    final there = referenceCursor == null ? null : reference?[referenceCursor!];
    if (here != null && there != null) {
      _stroke
        ..color = Studio.warn
        ..strokeWidth = 2;
      canvas.drawLine(at(there), at(here), _stroke);
    }
    if (there != null) canvas.drawCircle(at(there), 5, _dot(Studio.info));
    if (here != null) canvas.drawCircle(at(here), 6, _dot(Studio.accent));
  }

  @override
  bool shouldRepaint(PathCompare old) =>
      old.cursor != cursor ||
      old.referenceCursor != referenceCursor ||
      !identical(old.path, path) ||
      !identical(old.reference, reference);
}

Paint _dot(Color colour) => Paint()..color = colour;

/// Speed along the images: below the middle line while bending, above while rising.
class SpeedCurve extends CustomPainter {
  SpeedCurve({
    required this.speeds,
    required this.reference,
    required this.cursor,
  });

  final List<double?> speeds, reference;
  final int cursor;

  @override
  void paint(Canvas canvas, Size size) {
    var top = 0.0;
    for (final s in [...speeds, ...reference]) {
      if (s != null) top = math.max(top, s.abs());
    }
    if (top == 0 || speeds.length < 2 || size.isEmpty) return;
    double x(int i) => size.width * i / (speeds.length - 1);
    double y(double s) => size.height / 2 * (1 - 0.95 * s / top);
    _stroke
      ..color = Studio.hairline
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(0)), Offset(size.width, y(0)), _stroke);
    void draw(List<double?> values, Color colour, double width) {
      _stroke
        ..color = colour
        ..strokeWidth = width;
      for (var i = 1; i < values.length; i++) {
        final a = values[i - 1], b = values[i];
        if (a != null && b != null) {
          canvas.drawLine(Offset(x(i - 1), y(a)), Offset(x(i), y(b)), _stroke);
        }
      }
    }

    draw(reference, Studio.info, 2);
    draw(speeds, Studio.accent, 3);
    _stroke
      ..color = Studio.text
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(x(cursor), 0),
      Offset(x(cursor), size.height),
      _stroke,
    );
    if (speeds[cursor] case final s?) {
      canvas.drawCircle(Offset(x(cursor), y(s)), 5, _dot(Studio.accent));
    }
  }

  @override
  bool shouldRepaint(SpeedCurve old) =>
      old.cursor != cursor || !identical(old.speeds, speeds);
}
