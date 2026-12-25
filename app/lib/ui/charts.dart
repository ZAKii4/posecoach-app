/// B3: the two charts of the bilan, drawn without a chart library.
/// - the counting angle over the session, with the target zone (at or below `angle_down`,
///   green), the standing zone (at or above `angle_up`) and one marker per attempt
///   (green counted, red not counted);
/// - one bar per sub-score of the composite score;
/// - R5: a 5-axis radar of the sub-scores and a body map coloured by the measured errors.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../coaching/score.dart';
import '../core/thresholds.dart';
import '../session/heat_map.dart';
import '../session/session_controller.dart';
import 'theme.dart';

class AngleChartPainter extends CustomPainter {
  const AngleChartPainter({
    required this.trace,
    required this.reps,
    required this.up,
    required this.down,
  });

  final List<(int, double)> trace;
  final List<SessionRep> reps;
  final double up, down;

  @override
  void paint(Canvas canvas, Size size) {
    if (trace.length < 2) return;
    final t0 = trace.first.$1, t1 = trace.last.$1;
    final lo = math.min(down - 15, trace.map((p) => p.$2).reduce(math.min));
    final hi = math.max(up + 10, trace.map((p) => p.$2).reduce(math.max));
    double x(int t) => (t - t0) / math.max(1, t1 - t0) * size.width;
    double y(double a) => (hi - a) / (hi - lo) * size.height;
    canvas.drawRect(
      Rect.fromLTRB(0, y(down), size.width, size.height),
      Paint()..color = Studio.good.withValues(alpha: 0.14),
    );
    canvas.drawRect(
      Rect.fromLTRB(0, 0, size.width, y(up)),
      Paint()..color = Studio.muted.withValues(alpha: 0.10),
    );
    for (final r in reps) {
      final at = x(r.endT);
      canvas.drawLine(
        Offset(at, 0),
        Offset(at, size.height),
        Paint()
          ..color = (r.counted ? Studio.good : Studio.bad).withValues(
            alpha: 0.7,
          )
          ..strokeWidth = 2,
      );
    }
    final path = Path()..moveTo(x(trace.first.$1), y(trace.first.$2));
    for (final (t, a) in trace.skip(1)) {
      path.lineTo(x(t), y(a));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Studio.info
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(AngleChartPainter old) =>
      old.trace != trace || old.reps != reps;
}

/// Horizontal bars, one per measured sub-score (an unmeasured one says why).
class ScoreBars extends StatelessWidget {
  const ScoreBars(this.score, this.thresholds, {super.key});

  final RepScore score;
  final Thresholds thresholds;

  Color _colour(double v) => v >= thresholds.value('score', 'good_part')
      ? Studio.good
      : v >= thresholds.value('score', 'weak_part')
      ? Studio.warn
      : Studio.bad;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final e in score.parts.entries)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              SizedBox(width: 96, child: Text(scoreLabels[e.key]!)),
              Expanded(
                child: e.value == null
                    ? const Text(
                        'non mesuré',
                        style: TextStyle(color: Studio.muted),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: e.value! / 100,
                          minHeight: 12,
                          color: _colour(e.value!),
                          backgroundColor: Studio.surfaceHigh,
                        ),
                      ),
              ),
              SizedBox(
                width: 44,
                child: Text(
                  e.value == null ? '' : '${e.value!.round()}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontFeatures: Studio.tabular),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// R5: vertex of axis [i] of [n] for a value in 0-100 (axis 0 points up, clockwise).
Offset radarVertex(int i, int n, double value, Offset centre, double radius) {
  final angle = -math.pi / 2 + 2 * math.pi * i / n;
  final r = radius * value.clamp(0, 100) / 100;
  return centre + Offset(r * math.cos(angle), r * math.sin(angle));
}

/// R5: radar of the five sub-scores. An unmeasured axis is drawn dashed and grey, with no
/// vertex: the polygon joins the measured axes only (never a zero for a missing value).
class RadarPainter extends CustomPainter {
  RadarPainter(this.parts, {this.rings = 5});

  /// Sub-score name -> value (0-100) or null, in display order (`scoreLabels`).
  final Map<String, double?> parts;
  final int rings;

  /// Vertices of the measured axes, in axis order.
  List<Offset> vertices(Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * 0.72;
    final values = parts.values.toList();
    return [
      for (var i = 0; i < values.length; i++)
        if (values[i] case final v?)
          radarVertex(i, values.length, v, centre, radius),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * 0.72;
    final names = parts.keys.toList();
    final n = names.length;
    final grid = Paint()
      ..color = Studio.muted.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var k = 1; k <= rings; k++) {
      final ring = Path();
      for (var i = 0; i <= n; i++) {
        final p = radarVertex(i % n, n, 100 * k / rings, centre, radius);
        i == 0 ? ring.moveTo(p.dx, p.dy) : ring.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(ring, grid);
    }
    for (var i = 0; i < n; i++) {
      final end = radarVertex(i, n, 100, centre, radius);
      final measured = parts[names[i]] != null;
      if (measured) {
        canvas.drawLine(centre, end, grid);
      } else {
        const dashes = 8;
        for (var d = 0; d < dashes; d += 2) {
          canvas.drawLine(
            Offset.lerp(centre, end, d / dashes)!,
            Offset.lerp(centre, end, (d + 1) / dashes)!,
            grid,
          );
        }
      }
      final label = TextPainter(
        text: TextSpan(
          text: measured
              ? scoreLabels[names[i]] ?? names[i]
              : '${scoreLabels[names[i]] ?? names[i]} (n.m.)',
          style: TextStyle(
            fontFamily: Studio.font,
            color: measured ? Studio.text : Studio.muted,
            fontSize: 11,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // Pushed out by its own size: the text never covers the vertex.
      final tip = radarVertex(i, n, 100, centre, radius);
      final out = (tip - centre) / radius;
      final middle =
          tip +
          out * 8 +
          Offset(out.dx * label.width / 2, out.dy * label.height / 2);
      label.paint(
        canvas,
        Offset(
          (middle.dx - label.width / 2).clamp(
            0,
            math.max(0, size.width - label.width),
          ),
          middle.dy - label.height / 2,
        ),
      );
    }
    final points = vertices(size);
    if (points.length >= 3) {
      final area = Path()..addPolygon(points, true);
      canvas.drawPath(
        area,
        Paint()..color = Studio.accent.withValues(alpha: 0.25),
      );
      canvas.drawPath(
        area,
        Paint()
          ..color = Studio.accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    for (final p in points) {
      canvas.drawCircle(p, 4, Paint()..color = Studio.accent);
    }
  }

  @override
  bool shouldRepaint(RadarPainter old) => old.parts != parts;
}

Color heatColour(HeatLevel level) => switch (level) {
  HeatLevel.good => Studio.good,
  HeatLevel.warn => Studio.warn,
  HeatLevel.bad => Studio.bad,
  HeatLevel.unmeasured => Studio.surfaceHigh,
};

/// R5: a stylized body (front view) whose trunk, knees, elbows and feet take the colour of
/// their [HeatZone]; an unmeasured zone stays grey.
class BodyHeatPainter extends CustomPainter {
  BodyHeatPainter(this.zones);

  final List<HeatZone> zones;

  Color _zone(String name) => heatColour(
    zones
        .firstWhere(
          (z) => z.name == name,
          orElse: () =>
              HeatZone(name, name, HeatLevel.unmeasured, null, const []),
        )
        .level,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / 1.0, size.height / 2.0);
    final o = Offset((size.width - s) / 2, (size.height - 2 * s) / 2);
    Offset at(double x, double y) => o + Offset(x * s, y * s);
    final bone = Paint()
      ..color = Studio.muted.withValues(alpha: 0.6)
      ..strokeWidth = s * 0.06
      ..strokeCap = StrokeCap.round;
    // Skeleton (normalized: width 1, height 2).
    final segments = [
      (at(0.32, 0.42), at(0.22, 0.70)), (at(0.22, 0.70), at(0.18, 0.95)), //
      (at(0.68, 0.42), at(0.78, 0.70)), (at(0.78, 0.70), at(0.82, 0.95)),
      (at(0.40, 1.00), at(0.38, 1.40)), (at(0.38, 1.40), at(0.37, 1.82)),
      (at(0.60, 1.00), at(0.62, 1.40)), (at(0.62, 1.40), at(0.63, 1.82)),
    ];
    for (final (a, b) in segments) {
      canvas.drawLine(a, b, bone);
    }
    canvas.drawCircle(at(0.5, 0.22), s * 0.11, Paint()..color = Studio.muted);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromPoints(at(0.32, 0.38), at(0.68, 1.02)),
        Radius.circular(s * 0.08),
      ),
      Paint()..color = _zone('trunk'),
    );
    for (final p in [at(0.22, 0.70), at(0.78, 0.70)]) {
      canvas.drawCircle(p, s * 0.07, Paint()..color = _zone('elbows'));
    }
    for (final p in [at(0.38, 1.40), at(0.62, 1.40)]) {
      canvas.drawCircle(p, s * 0.08, Paint()..color = _zone('knees'));
    }
    for (final x in [0.33, 0.67]) {
      canvas.drawOval(
        Rect.fromCenter(center: at(x, 1.86), width: s * 0.2, height: s * 0.09),
        Paint()..color = _zone('feet'),
      );
    }
  }

  @override
  bool shouldRepaint(BodyHeatPainter old) => old.zones != zones;
}
