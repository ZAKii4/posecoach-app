/// Cards and charts of the history: records, trophies, progress line, activity calendar and
/// week comparison.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../session/achievements.dart';
import '../session/dashboard.dart';
import '../session/history.dart';
import 'session_screen.dart' show exerciseLabels;
import 'studio_widgets.dart';
import 'theme.dart';

class RecordCard extends StatelessWidget {
  const RecordCard({super.key, required this.exercise, required this.entries});

  final String exercise;
  final List<HistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final records = recordsOf(entries, exercise);
    double? best(double? Function(HistoryEntry) of) {
      double? top;
      for (final e in entries) {
        final v = of(e);
        if (v != null && (top == null || v > top)) top = v;
      }
      return top;
    }

    final score = best((e) => e.meanScore);
    final range = best((e) => e.meanRangeDeg);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: StudioCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exerciseLabels[exercise] ?? exercise,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              '${records.sessions} séances · record : ${records.mostReps} répétitions'
              '${records.bestRegularity == null ? '' : ' · régularité ${records.bestRegularity!.round()}'}'
              '${records.bestJumpM == null ? '' : ' · saut ${(records.bestJumpM! * 100).round()} cm'}',
              style: const TextStyle(color: Studio.muted),
            ),
            if (score != null || range != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (score != null)
                    Expanded(
                      child: MetricTile(
                        label: 'Meilleur score',
                        value: '${score.round()}',
                        unit: '/100',
                      ),
                    ),
                  if (score != null && range != null) const SizedBox(width: 8),
                  if (range != null)
                    Expanded(
                      child: MetricTile(
                        label: 'Amplitude',
                        value: '${range.round()}',
                        unit: '°',
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The eight trophies: unlocked ones in colour with their date, locked ones grey with how.
class TrophyGallery extends StatelessWidget {
  const TrophyGallery({super.key, required this.trophies});

  final List<Trophy> trophies;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth - 8) / 2;
      return Wrap(
        key: const Key('trophy_gallery'),
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in trophies)
            SizedBox(
              width: width,
              child: Semantics(
                label:
                    '${t.name}, ${t.unlocked ? 'débloqué' : 'verrouillé : ${t.how}'}',
                excludeSemantics: true,
                child: StudioCard(
                  tone: t.unlocked ? StudioTone.record : StudioTone.neutral,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        t.unlocked
                            ? Icons.emoji_events_rounded
                            : Icons.lock_outline_rounded,
                        color: t.unlocked ? Studio.record : Studio.muted,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: t.unlocked ? Studio.text : Studio.muted,
                        ),
                      ),
                      Text(
                        t.unlocked
                            ? 'Le ${t.unlockedAt!.day}/${t.unlockedAt!.month}'
                            : t.how,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Studio.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// A line through one value per session, oldest on the left, with a soft fill below and the
/// first and last values written; the axis starts at 0.
class ProgressChart extends CustomPainter {
  ProgressChart(this.values, {this.colour = Studio.accent});

  final List<double> values;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final top = values.reduce((a, b) => a > b ? a : b);
    final scale = top <= 0 ? 0.0 : (size.height - 28) / top;
    final base = size.height - 8;
    Offset at(int i) => Offset(
      values.length == 1
          ? size.width / 2
          : 8 + (size.width - 16) * i / (values.length - 1),
      base - values[i] * scale,
    );
    canvas.drawLine(
      Offset(0, base),
      Offset(size.width, base),
      Paint()
        ..color = Colors.white24
        ..strokeWidth = 1,
    );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    final fill = Path.from(path)
      ..lineTo(at(values.length - 1).dx, base)
      ..lineTo(at(0).dx, base)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [colour.withValues(alpha: 0.35), colour.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = colour
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
    final dot = Paint()..color = colour;
    for (var i = 0; i < values.length; i++) {
      canvas.drawCircle(at(i), 3.5, dot);
    }
    for (final i in {0, values.length - 1}) {
      final label = TextPainter(
        text: TextSpan(
          text: values[i].round().toString(),
          style: const TextStyle(
            fontFamily: Studio.font,
            color: Studio.text,
            fontSize: 12,
            fontFeatures: Studio.tabular,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final p = at(i);
      label.paint(
        canvas,
        Offset(
          (p.dx - label.width / 2).clamp(0, size.width - label.width),
          p.dy - label.height - 4,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(ProgressChart old) =>
      old.values != values || old.colour != colour;
}

/// Activity calendar: one rounded square per day (columns = weeks, Monday on top),
/// darker with more repetitions (four levels relative to the busiest day).
class ActivityCalendar extends StatelessWidget {
  const ActivityCalendar({super.key, required this.days});

  final List<int> days;

  @override
  Widget build(BuildContext context) {
    final active = days.where((d) => d > 0).length;
    return Semantics(
      label:
          '$active jours actifs sur les ${days.length ~/ 7} dernières semaines',
      excludeSemantics: true,
      child: AspectRatio(
        aspectRatio: (days.length ~/ 7) / 7,
        child: CustomPaint(painter: _CalendarPainter(days)),
      ),
    );
  }
}

class _CalendarPainter extends CustomPainter {
  _CalendarPainter(this.days);

  final List<int> days;

  @override
  void paint(Canvas canvas, Size size) {
    final weeks = days.length ~/ 7;
    final cell = math.min(size.width / weeks, size.height / 7);
    final gap = cell * 0.18;
    final most = days.fold(0, math.max);
    final paint = Paint();
    for (var i = 0; i < days.length; i++) {
      final level = most == 0 || days[i] == 0
          ? 0
          : (3 * days[i] / most).ceil().clamp(1, 3);
      paint.color = level == 0
          ? Studio.surfaceHigh
          : Studio.accent.withValues(alpha: 0.25 + 0.25 * level);
      final rect = Rect.fromLTWH(
        (i ~/ 7) * cell + gap / 2,
        (i % 7) * cell + gap / 2,
        cell - gap,
        cell - gap,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter old) => old.days != days;
}

/// "7 derniers jours" against the 7 before: repetitions, sessions, mean score, each with
/// its change. A change is shown only when both windows have a value.
class WeekCard extends StatelessWidget {
  const WeekCard({super.key, required this.comparison});

  final WeekComparison comparison;

  @override
  Widget build(BuildContext context) {
    final c = comparison.current, p = comparison.previous;
    final hadBefore = p.sessions > 0;
    return StudioCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '7 derniers jours',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            hadBefore
                ? 'comparés aux 7 jours d’avant'
                : 'aucune séance les 7 jours d’avant : pas de comparaison',
            style: const TextStyle(color: Studio.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: MetricTile(
                  label: 'Répétitions',
                  value: '${c.reps}',
                  delta: hadBefore
                      ? DeltaBadge(
                          delta: (c.reps - p.reps).toDouble(),
                          unit: '',
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MetricTile(
                  label: 'Séances',
                  value: '${c.sessions}',
                  delta: hadBefore
                      ? DeltaBadge(
                          delta: (c.sessions - p.sessions).toDouble(),
                          unit: '',
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MetricTile(
                  label: 'Score',
                  value: c.meanScore == null ? '–' : '${c.meanScore!.round()}',
                  delta: c.meanScore != null && p.meanScore != null
                      ? DeltaBadge(
                          delta: c.meanScore! - p.meanScore!,
                          unit: 'pts',
                        )
                      : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
