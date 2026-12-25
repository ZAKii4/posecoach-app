/// Studio Pro: the app's high-end building blocks, on the tokens of theme.dart.
/// Every animation is finite (TweenAnimationBuilder), so widget tests can settle.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

enum StudioTone { neutral, success, warn, record }

Color toneColour(StudioTone tone) => switch (tone) {
  StudioTone.neutral => Studio.hairline,
  StudioTone.success => Studio.good,
  StudioTone.warn => Studio.warn,
  StudioTone.record => Studio.record,
};

/// Deep surface, soft vertical gradient, 1 px luminous border, 22 px corners.
class StudioCard extends StatelessWidget {
  const StudioCard({
    super.key,
    required this.child,
    this.tone = StudioTone.neutral,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final StudioTone tone;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final edge = toneColour(tone);
    final accented = tone != StudioTone.neutral;
    final radius = BorderRadius.circular(Studio.cardRadius);
    final body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accented
                ? Color.alphaBlend(edge.withValues(alpha: 0.10), Studio.surface)
                : Studio.surface,
            Studio.surfaceDeep,
          ],
        ),
        border: Border.all(
          color: accented ? edge.withValues(alpha: 0.55) : Studio.hairline,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return body;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(borderRadius: radius, onTap: onTap, child: body),
    );
  }
}

/// Floating, semi-opaque pill readable over any camera image.
class HudPill extends StatelessWidget {
  const HudPill({
    super.key,
    required this.text,
    this.icon,
    this.colour = Studio.text,
    this.semanticsLabel,
  });

  final String text;
  final IconData? icon;
  final Color colour;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticsLabel ?? text,
    excludeSemantics: semanticsLabel != null,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Studio.hudFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Studio.hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: colour),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colour,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFeatures: Studio.tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Colour of a 0-100 score: red under 50, amber under 80, green above (presentation bands).
Color scoreColour(double score) => score >= 80
    ? Studio.good
    : score >= 50
    ? Studio.warn
    : Studio.bad;

/// Animated ring with a /100 score in its centre; null score: grey ring and a dash.
class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.score,
    this.size = 132,
    this.caption,
  });

  final double? score;
  final double size;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final target = (score ?? 0).clamp(0.0, 100.0);
    return Semantics(
      label: score == null
          ? 'Score non mesuré'
          : 'Score ${score!.round()} sur 100',
      excludeSemantics: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: target),
        duration: Studio.motion,
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: RingPainter(
              fraction: score == null ? 0 : value / 100,
              colour: score == null ? Studio.muted : scoreColour(target),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    score == null ? '–' : '${value.round()}',
                    style: TextStyle(
                      fontSize: size * 0.30,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: Studio.text,
                      fontFeatures: Studio.tabular,
                    ),
                  ),
                  Text(
                    caption ?? '/100',
                    style: TextStyle(
                      fontSize: size * 0.10,
                      color: Studio.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Track plus a gradient arc from the top, clockwise, over [fraction] of the turn.
class RingPainter extends CustomPainter {
  const RingPainter({required this.fraction, required this.colour});

  final double fraction;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.09;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = Studio.surfaceHigh
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    final f = fraction.clamp(0.0, 1.0);
    if (f <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * f,
      false,
      Paint()
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: 2 * math.pi,
          transform: const GradientRotation(-math.pi / 2),
          colors: [colour.withValues(alpha: 0.55), colour],
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.fraction != fraction || old.colour != colour;
}

/// "+5 pts", "−12 %", "+7°": green when the change is an improvement, red otherwise.
class DeltaBadge extends StatelessWidget {
  const DeltaBadge({
    super.key,
    required this.delta,
    required this.unit,
    this.higherIsBetter = true,
    this.decimals = 0,
  });

  final double delta;
  final String unit;
  final bool higherIsBetter;
  final int decimals;

  static String format(double delta, String unit, {int decimals = 0}) {
    final magnitude = delta.abs().toStringAsFixed(decimals);
    final sign = delta > 0 ? '+' : (delta < 0 ? '−' : '±');
    final gap = unit == '°' || unit.isEmpty ? '' : ' ';
    return '$sign$magnitude$gap$unit';
  }

  @override
  Widget build(BuildContext context) {
    final rounded = double.parse(delta.toStringAsFixed(decimals));
    final better = higherIsBetter ? rounded > 0 : rounded < 0;
    final colour = rounded == 0
        ? Studio.muted
        : (better ? Studio.good : Studio.bad);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          format(rounded, unit, decimals: decimals),
          style: TextStyle(
            color: colour,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            fontFeatures: Studio.tabular,
          ),
        ),
      ),
    );
  }
}

/// Compact sports metric: small caps label, big tabular value, optional unit and delta.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.delta,
    this.icon,
    this.caption,
  });

  final String label, value;
  final String? unit;

  /// One small muted line under the value (e.g. "record 9").
  final String? caption;
  final DeltaBadge? delta;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => StudioCard(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: Studio.muted),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label.toUpperCase(),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.8,
                  color: Studio.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              text: value,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: Studio.text,
                fontFeatures: Studio.tabular,
              ),
              children: [
                if (unit != null)
                  TextSpan(
                    text: ' $unit',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Studio.muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (caption case final text?)
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: Studio.muted),
          ),
        if (delta != null) ...[const SizedBox(height: 6), delta!],
      ],
    ),
  );
}

/// Elegant empty state: a geometric illustration and one sentence.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Column(
      children: [
        SizedBox.square(
          dimension: 120,
          child: CustomPaint(
            painter: const EmptyIllustration(),
            child: Center(child: Icon(icon, size: 40, color: Studio.accent)),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Studio.muted),
        ),
      ],
    ),
  );
}

/// Concentric rings and a dotted orbit: a calm, on-brand illustration.
class EmptyIllustration extends CustomPainter {
  const EmptyIllustration();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    for (final (k, a) in const [(1.0, 0.10), (0.75, 0.18), (0.5, 0.30)]) {
      canvas.drawCircle(
        c,
        r * k - 1,
        Paint()
          ..color = Studio.accent.withValues(alpha: a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    final dot = Paint()..color = Studio.accent.withValues(alpha: 0.5);
    for (var i = 0; i < 12; i++) {
      final angle = i * math.pi / 6;
      canvas.drawCircle(
        c + Offset.fromDirection(angle, r * 0.88),
        i.isEven ? 2.5 : 1.5,
        dot,
      );
    }
  }

  @override
  bool shouldRepaint(EmptyIllustration old) => false;
}
