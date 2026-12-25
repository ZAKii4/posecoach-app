/// Revue : courbes d'angle de la répétition inspectée et de la référence, alignées par phase.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Counting angle along the inspected repetition (thick) and along the reference at the
/// same share of the movement (thin blue), with the target depth and a cursor on the image shown. A missing
/// angle breaks the line (never interpolated).
class AngleCurves extends CustomPainter {
  AngleCurves({
    required this.inspected,
    required this.reference,
    required this.cursor,
    this.target,
  });

  final List<double?> inspected, reference;
  final int cursor;
  final double? target;

  static final _line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    final values = [...inspected, ...reference, ?target].whereType<double>();
    if (values.isEmpty || inspected.length < 2) return;
    var lo = values.reduce(math.min), hi = values.reduce(math.max);
    if (hi - lo < 10) {
      lo -= 5;
      hi += 5;
    }
    final n = inspected.length;
    double x(int i) => size.width * i / (n - 1);
    double y(double a) => size.height * (1 - (a - lo) / (hi - lo));
    if (target case final t?) {
      final p = Paint()
        ..color = Studio.good.withValues(alpha: 0.6)
        ..strokeWidth = 1;
      for (var px = 0.0; px < size.width; px += 8) {
        canvas.drawLine(Offset(px, y(t)), Offset(px + 4, y(t)), p);
      }
    }
    void draw(List<double?> series, Color colour, double width) {
      _line
        ..color = colour
        ..strokeWidth = width;
      for (var i = 1; i < series.length; i++) {
        final a = series[i - 1], b = series[i];
        if (a == null || b == null) continue;

        canvas.drawLine(Offset(x(i - 1), y(a)), Offset(x(i), y(b)), _line);
      }
    }

    draw(reference, Studio.info, 2);
    draw(inspected, Studio.accent, 3);
    final cx = x(cursor.clamp(0, n - 1));
    canvas.drawLine(
      Offset(cx, 0),
      Offset(cx, size.height),
      Paint()
        ..color = Studio.text.withValues(alpha: 0.7)
        ..strokeWidth = 1.5,
    );
    if (inspected[cursor.clamp(0, n - 1)] case final a?) {
      canvas.drawCircle(Offset(cx, y(a)), 5, Paint()..color = Studio.accent);
    }
  }

  @override
  bool shouldRepaint(AngleCurves old) =>
      old.cursor != cursor ||
      old.inspected != inspected ||
      old.reference != reference;
}
