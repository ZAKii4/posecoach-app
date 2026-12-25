/// The placement guide in three illustrated steps: phone at hip height, 3 m back, side on
/// (within 15° of the profile: beyond 20° the 2D depth is misjudged, D2).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const onboardingSteps = [
  (
    title: 'Pose l’iPhone à hauteur de hanches',
    body:
        'Calé à la verticale sur une chaise ou une étagère, écran vers toi. '
        'Il ne doit plus bouger pendant la séance.',
  ),
  (
    title: 'Recule à environ 3 m',
    body:
        'Tout le corps doit tenir dans l’image, de la tête aux pieds, '
        'avec une marge. Le cadre passe au vert quand c’est bon.',
  ),
  (
    title: 'Mets-toi de profil',
    body:
        'Ton côté face au téléphone, à moins de 15° : au-delà de 20°, '
        'l’angle du genou vu en 2D se trompe sur la profondeur.',
  ),
];

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == onboardingSteps.length - 1;
    return Scaffold(
      appBar: AppBar(title: const Text('Poser l’iPhone')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (p) => setState(() => _page = p),
                children: [
                  for (var i = 0; i < onboardingSteps.length; i++)
                    SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          Semantics(
                            label: 'Illustration de l’étape ${i + 1}',
                            child: SizedBox(
                              height: 220,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: PlacementIllustration(i),
                              ),
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Étape ${i + 1} / ${onboardingSteps.length}',
                            style: const TextStyle(color: Studio.accent),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            onboardingSteps[i].title,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            onboardingSteps[i].body,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Studio.muted,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < onboardingSteps.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    margin: const EdgeInsets.all(4),
                    width: i == _page ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _page ? Studio.accent : Studio.surfaceHigh,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: last
                      ? widget.onDone
                      : () => _pages.nextPage(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                        ),
                  child: Text(last ? 'C’est compris' : 'Suivant'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Line drawings of the three steps (side views, then a top view for the angle).
class PlacementIllustration extends CustomPainter {
  const PlacementIllustration(this.step);

  final int step;

  static final _line = Paint()
    ..color = Studio.text
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round;
  static final _accent = Paint()
    ..color = Studio.accent
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round;

  void _person(Canvas canvas, Offset feet, double h) {
    final hip = feet - Offset(0, h * 0.48);
    final neck = feet - Offset(0, h * 0.85);
    canvas.drawCircle(feet - Offset(0, h * 0.93), h * 0.07, _line);
    canvas.drawLine(neck, hip, _line);
    canvas.drawLine(hip, feet + Offset(-h * 0.08, 0), _line);
    canvas.drawLine(hip, feet + Offset(h * 0.08, 0), _line);
    canvas.drawLine(
      neck + Offset(0, h * 0.05),
      hip - Offset(h * 0.14, h * 0.05),
      _line,
    );
  }

  void _phone(Canvas canvas, Offset centre, double h) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: centre, width: h * 0.5, height: h),
      Radius.circular(h * 0.1),
    );
    canvas.drawRRect(rect, Paint()..color = Studio.surfaceHigh);
    canvas.drawRRect(rect, _accent);
  }

  void _text(Canvas canvas, String text, Offset at) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontFamily: Studio.font,
          color: Studio.accent,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ground = size.height - 16;
    canvas.drawLine(
      Offset(8, ground),
      Offset(size.width - 8, ground),
      Paint()
        ..color = Studio.muted.withValues(alpha: 0.5)
        ..strokeWidth = 2,
    );
    final h = size.height * 0.8;
    switch (step) {
      case 0:
        // Phone on a stool at hip height, person standing beside.
        final stoolX = size.width * 0.35;
        final hipY = ground - h * 0.48;
        canvas.drawLine(
          Offset(stoolX - 20, ground),
          Offset(stoolX - 20, hipY + 30),
          _line,
        );
        canvas.drawLine(
          Offset(stoolX + 20, ground),
          Offset(stoolX + 20, hipY + 30),
          _line,
        );
        canvas.drawLine(
          Offset(stoolX - 28, hipY + 30),
          Offset(stoolX + 28, hipY + 30),
          _line,
        );
        _phone(canvas, Offset(stoolX, hipY + 6), 44);
        _person(canvas, Offset(size.width * 0.7, ground), h);
        final dash = Paint()
          ..color = Studio.accent.withValues(alpha: 0.6)
          ..strokeWidth = 2;
        for (var x = stoolX + 20; x < size.width * 0.7; x += 12) {
          canvas.drawLine(Offset(x, hipY), Offset(x + 6, hipY), dash);
        }
      case 1:
        // Phone, a 3 m arrow, the whole body in the camera cone.
        final phone = Offset(size.width * 0.12, ground - h * 0.48);
        _phone(canvas, phone, 40);
        final feet = Offset(size.width * 0.82, ground);
        _person(canvas, feet, h * 0.9);
        final cone = Paint()..color = Studio.accent.withValues(alpha: 0.12);
        canvas.drawPath(
          Path()
            ..moveTo(phone.dx + 12, phone.dy)
            ..lineTo(size.width - 8, ground - h * 0.98)
            ..lineTo(size.width - 8, ground)
            ..close(),
          cone,
        );
        final y = ground - 8;
        canvas.drawLine(Offset(phone.dx, y), Offset(feet.dx - 20, y), _accent);
        canvas.drawLine(
          Offset(feet.dx - 20, y),
          Offset(feet.dx - 30, y - 6),
          _accent,
        );
        canvas.drawLine(
          Offset(feet.dx - 20, y),
          Offset(feet.dx - 30, y + 6),
          _accent,
        );
        _text(canvas, '≈ 3 m', Offset((phone.dx + feet.dx) / 2, y - 18));
      default:
        // Top view: phone below, person seen from above, the ±15° tolerance cone.
        final c = Offset(size.width / 2, size.height * 0.38);
        final phone = Offset(size.width / 2, size.height * 0.92);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: phone, width: 44, height: 18),
            const Radius.circular(6),
          ),
          _accent,
        );
        final sector = Paint()..color = Studio.good.withValues(alpha: 0.18);
        const tol = 15 * math.pi / 180;
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: 70),
          -tol,
          2 * tol,
          true,
          sector,
        );
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: 70),
          math.pi - tol,
          2 * tol,
          true,
          sector,
        );
        // Shoulders line, perpendicular to the optical axis: a profile view.
        canvas.drawLine(
          c - const Offset(60, 0),
          c + const Offset(60, 0),
          _line,
        );
        canvas.drawCircle(c, 16, _line);
        canvas.drawLine(c, c - const Offset(0, 26), _accent); // nose: facing up
        _text(canvas, '± 15°', c + const Offset(0, 46));
        final axis = Paint()
          ..color = Studio.muted
          ..strokeWidth = 1.5;
        for (var y = phone.dy - 14; y > c.dy + 20; y -= 12) {
          canvas.drawLine(Offset(c.dx, y), Offset(c.dx, y - 6), axis);
        }
    }
  }

  @override
  bool shouldRepaint(PlacementIllustration old) => old.step != step;
}
