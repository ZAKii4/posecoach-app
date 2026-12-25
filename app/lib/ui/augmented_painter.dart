/// B1: augmented layer over the live skeleton: joint and trunk arcs, depth gauge, centre of
/// mass over the feet, placement frame and countdown. Geometry and colours: overlay.dart.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';

import '../coaching/pacer.dart';
import '../coaching/rep_counter.dart';
import '../core/mirror.dart';
import '../core/model.dart';
import '../core/thresholds.dart';
import '../core/uncertainty.dart';
import '../session/session_controller.dart';
import 'overlay.dart';
import 'theme.dart';

/// Depth rail: on the right edge, over the middle half of the height; quarter ticks and the
/// target (full depth) at the bottom.
({Rect rail, List<double> ticks, double targetY}) depthRail(
  Size size, {
  bool left = false,
}) {
  const width = 16.0;
  final rail = Rect.fromLTWH(
    left ? 18 : size.width - width - 18,
    size.height * 0.25,
    width,
    size.height * 0.5,
  );
  return (
    rail: rail,
    ticks: [
      for (final q in const [0.25, 0.5, 0.75]) rail.top + rail.height * q,
    ],
    targetY: rail.bottom,
  );
}

class AugmentedPainter extends CustomPainter {
  const AugmentedPainter({
    required this.thresholds,
    required this.exercise,
    required this.update,
    required this.placement,
    this.countdown,
    this.gestureProgress = 0,
    this.pacer,
    this.railOnLeft = false,
    this.edges = const {},
    this.mirror = false,
  });

  /// Front camera: the skeleton is reflected, the texts are not.
  final bool mirror;

  /// M10: edges of the placement frame where a part of the body is missing.
  final Set<FrameEdge> edges;

  /// The depth rail goes on the side opposite the performance HUD.
  final bool railOnLeft;

  final Thresholds thresholds;
  final String exercise;
  final SessionUpdate? update;
  final PlacementPhase placement;
  final int? countdown;
  final double gestureProgress;
  final PacerState? pacer;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _placementFrame(canvas, size);
    var frame = update?.smoothFrame;
    if (mirror && frame != null) frame = reflectX(frame);
    final features = update?.features;
    if (frame != null && features != null) {
      _arc(canvas, size, frame);
      _gauge(canvas, size);
      _com(canvas, size, frame);
    }
    if (countdown case final n?) _bigNumber(canvas, size, '$n');
    if (gestureProgress > 0) _gestureRing(canvas, size, gestureProgress);
  }

  void _gestureRing(Canvas canvas, Size size, double progress) {
    final centre = Offset(size.width / 2, 54);
    const radius = 26.0;
    final rect = Rect.fromCircle(center: centre, radius: radius);
    canvas.drawCircle(centre, radius, Paint()..color = const Color(0xAA0D1117));
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..color = const Color(0x44FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..color = green
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
    _label(
      canvas,
      'Fin ${(progress * 100).round()} %',
      centre + const Offset(-34, 30),
      green,
    );
  }

  void _placementFrame(Canvas canvas, Size size) {
    if (placement == PlacementPhase.go) return;
    final ok = placement != PlacementPhase.searching;
    final margin = thresholds.value('quality', 'framing_margin');
    final rect = Rect.fromLTRB(
      margin * size.width,
      margin * size.height,
      (1 - margin) * size.width,
      (1 - margin) * size.height,
    );
    final paint = Paint()
      ..color = (ok ? green : const Color(0xFFFFFFFF)).withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = ok ? 6 : 3;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(18)),
      paint,
    );
    if (ok) return;
    final missing = Paint()
      ..color = amber
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    const inset = 26.0;
    for (final edge in edges) {
      final (a, b) = switch (edge) {
        FrameEdge.left => (rect.topLeft, rect.bottomLeft),
        FrameEdge.right => (rect.topRight, rect.bottomRight),
        FrameEdge.top => (rect.topLeft, rect.topRight),
        FrameEdge.bottom => (rect.bottomLeft, rect.bottomRight),
      };
      final along = (b - a) / (b - a).distance * inset;
      canvas.drawLine(a + along, b - along, missing);
    }
  }

  void _arc(Canvas canvas, Size size, PoseFrame frame) {
    final arc = jointArc(
      frame,
      exercise,
      thresholds.visibilityMin,
      thresholds.value('overlay', 'arc_radius_ratio'),
      size.width,
      size.height,
    );
    if (arc == null) return;
    final p = depthProgress(thresholds, exercise, arc.degrees) ?? 0;
    final colour = progressColor(thresholds, p);
    final sigma = arc.indices == null
        ? null
        : angleUncertaintyDeg(
            frame,
            arc.indices!.$1,
            arc.indices!.$2,
            arc.indices!.$3,
            thresholds,
          );
    final uncertain =
        sigma != null && sigma >= thresholds.value('uncertainty', 'high_deg');
    final rect = Rect.fromCircle(center: arc.centre, radius: arc.radius);
    canvas.drawArc(
      rect,
      arc.start,
      arc.sweep,
      true,
      Paint()..color = colour.withValues(alpha: uncertain ? 0.14 : 0.28),
    );
    canvas.drawArc(
      rect,
      arc.start,
      arc.sweep,
      false,
      Paint()
        ..color = colour.withValues(alpha: uncertain ? 0.55 : 1.0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    final label = sigma == null
        ? '${arc.degrees.round()}°'
        : '${arc.degrees.round()}° ± ${sigma < 1 ? sigma.toStringAsFixed(1) : sigma.round()}°';
    _label(canvas, label, arc.centre + const Offset(14, -26), colour);
  }

  void _gauge(Canvas canvas, Size size) {
    final angle = countingAngle(
      update!.features!,
      exercise == 'dips' ? 'elbow' : 'knee',
    );
    final p = depthProgress(thresholds, exercise, angle);
    if (p == null) return;
    final layout = depthRail(size, left: railOnLeft);
    final rail = layout.rail;
    final radius = Radius.circular(rail.width / 2);
    // Rail: dark glass with a hairline border.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rail.inflate(4),
        radius + const Radius.circular(4),
      ),
      Paint()..color = const Color(0xCC0B0F14),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rail, radius),
      Paint()
        ..color = const Color(0x33FFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // Graduation: quarter ticks, and the target notch at full depth.
    final tick = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 1.5;
    for (final y in layout.ticks) {
      canvas.drawLine(Offset(rail.left - 6, y), Offset(rail.left - 1, y), tick);
    }
    canvas.drawLine(
      Offset(rail.left - 10, layout.targetY),
      Offset(rail.right + 6, layout.targetY),
      Paint()
        ..color = green
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    _label(
      canvas,
      'cible',
      Offset(
        railOnLeft ? rail.right + 12 : rail.left - 52,
        layout.targetY - 11,
      ),
      green,
      size: 14,
    );
    // Luminous fill: a blurred glow under a red-to-live-colour gradient.
    final colour = progressColor(thresholds, p);
    if (p > 0) {
      final fill = Rect.fromLTWH(
        rail.left,
        rail.top,
        rail.width,
        rail.height * p,
      );
      final shape = RRect.fromRectAndRadius(fill, radius);
      canvas.drawRRect(
        shape,
        Paint()
          ..color = colour.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colour.withValues(alpha: 0.65), colour],
          ).createShader(fill),
      );
      canvas.drawLine(
        Offset(rail.left - 2, fill.bottom),
        Offset(rail.right + 2, fill.bottom),
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
    // R3: live tempo pacer marker sliding along the rail.
    if (pacer case final target?) {
      final y = rail.top + rail.height * target.targetDepth.clamp(0.0, 1.0);
      final marker = Offset(rail.center.dx, y);
      canvas.drawCircle(
        marker,
        13,
        Paint()
          ..color = const Color(0x6640C4FF)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawCircle(marker, 9, Paint()..color = const Color(0xFF40C4FF));
      canvas.drawCircle(
        marker,
        9,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
      _label(
        canvas,
        target.phaseLabel,
        Offset(railOnLeft ? rail.right + 18 : rail.left - 96, y - 10),
        const Color(0xFF40C4FF),
        pill: true,
      );
    }
  }

  void _com(Canvas canvas, Size size, PoseFrame frame) {
    final com = centreOfMassOverlay(frame, thresholds);
    if (com == null) return;
    final over = com.overFeet;
    final colour = over == null
        ? const Color(0xFFFFFFFF)
        : (over.abs() <= 1 ? green : red);
    final at = Offset(com.point.dx * size.width, com.point.dy * size.height);
    final dashes = Paint()
      ..color = colour.withValues(alpha: 0.6)
      ..strokeWidth = 2;
    for (var y = at.dy; y < size.height; y += 14) {
      canvas.drawLine(
        Offset(at.dx, y),
        Offset(at.dx, math.min(y + 7, size.height)),
        dashes,
      );
    }
    canvas.drawCircle(at, 9, Paint()..color = colour);
    canvas.drawCircle(
      at,
      9,
      Paint()
        ..color = const Color(0xFF000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  void _label(
    Canvas canvas,
    String text,
    Offset at,
    Color colour, {
    double size = 18,
    bool pill = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: Studio.font,
          color: colour,
          fontSize: size,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          shadows: const [Shadow(blurRadius: 4)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (pill) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            at.dx - 8,
            at.dy - 3,
            painter.width + 16,
            painter.height + 6,
          ),
          const Radius.circular(999),
        ),
        Paint()..color = const Color(0xCC0B0F14),
      );
    }
    painter.paint(canvas, at);
  }

  void _bigNumber(Canvas canvas, Size size, String text) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontFamily: Studio.font,
          color: Color(0xFFFFFFFF),
          fontSize: 140,
          fontWeight: FontWeight.w800,
          shadows: [Shadow(blurRadius: 18)],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        (size.width - painter.width) / 2,
        (size.height - painter.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(AugmentedPainter old) =>
      old.update != update ||
      old.placement != placement ||
      old.countdown != countdown ||
      old.gestureProgress != gestureProgress ||
      old.pacer != pacer ||
      old.railOnLeft != railOnLeft ||
      old.mirror != mirror ||
      !setEquals(old.edges, edges);
}
