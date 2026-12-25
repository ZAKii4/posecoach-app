/// M0 / V5: image quality (brightness, sharpness, framing), the only image-level measures.
///
/// Mirror of `lab/posecoach/quality.py`, identical to OpenCV 5.1 (gray conversion to the
/// integer, Laplacian with BORDER_REFLECT_101). Concept: docs/vision/V5-controle-image.md.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'model.dart';
import 'thresholds.dart';

/// Shoulders, hips, knees, ankles: the whole body must be in the image.
const framingLandmarks = [11, 12, 23, 24, 25, 26, 27, 28];

/// 8-bit gray of a BGRA buffer whose rows are [bytesPerRow] long (padding ignored).
/// Y = (3735 B + 19235 G + 9798 R + 16384) >> 15, as cv2.cvtColor(BGR2GRAY).
Uint8List grayFromBgra(
  Uint8List bytes,
  int width,
  int height,
  int bytesPerRow,
) {
  final gray = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    final row = y * bytesPerRow;
    for (var x = 0; x < width; x++) {
      final i = row + 4 * x;
      gray[y * width + x] =
          (3735 * bytes[i] +
              19235 * bytes[i + 1] +
              9798 * bytes[i + 2] +
              16384) >>
          15;
    }
  }
  return gray;
}

/// Mean gray level, from 0 (black) to 255 (white).
double brightness(Uint8List gray) {
  if (gray.isEmpty) return 0;
  var sum = 0;
  for (final v in gray) {
    sum += v;
  }
  return sum / gray.length;
}

int _reflect101(int i, int n) {
  if (n == 1) return 0;
  if (i < 0) return -i;
  if (i >= n) return 2 * n - 2 - i;
  return i;
}

/// Variance of the Laplacian (4-neighbour kernel): low when the image has few sharp edges.
double sharpness(Uint8List gray, int width, int height) {
  final n = width * height;
  if (n == 0) return 0;
  final lap = Float64List(n);
  for (var y = 0; y < height; y++) {
    final up = _reflect101(y - 1, height) * width;
    final down = _reflect101(y + 1, height) * width;
    final row = y * width;
    for (var x = 0; x < width; x++) {
      final left = _reflect101(x - 1, width), right = _reflect101(x + 1, width);
      lap[row + x] =
          (gray[up + x] +
                  gray[down + x] +
                  gray[row + left] +
                  gray[row + right] -
                  4 * gray[row + x])
              .toDouble();
    }
  }
  var mean = 0.0;
  for (final v in lap) {
    mean += v;
  }
  mean /= n;
  var variance = 0.0;
  for (final v in lap) {
    variance += (v - mean) * (v - mean);
  }
  return variance / n;
}

/// Backlight cue: mean gray inside the box of the visible landmarks over the mean outside.
/// Box: floor(min) to ceil(max) of the pixel coordinates, clipped. Null with no visible
/// landmark, an empty box or outside, or a black outside. Mirror of `subject_ratio`.
double? subjectRatio(
  Uint8List gray,
  int width,
  int height,
  List<Landmark> landmarks,
  double visibilityMin,
) {
  double? minX, maxX, minY, maxY;
  for (final p in landmarks) {
    if (!(p.v >= visibilityMin)) continue;
    final x = p.x * width, y = p.y * height;
    minX = minX == null || x < minX ? x : minX;
    maxX = maxX == null || x > maxX ? x : maxX;
    minY = minY == null || y < minY ? y : minY;
    maxY = maxY == null || y > maxY ? y : maxY;
  }
  if (minX == null) return null;
  final x0 = math.max(0, minX.floor()), x1 = math.min(width, maxX!.ceil());
  final y0 = math.max(0, minY!.floor()), y1 = math.min(height, maxY!.ceil());
  final insideN = math.max(0, x1 - x0) * math.max(0, y1 - y0);
  final outsideN = width * height - insideN;
  if (insideN == 0 || outsideN == 0) return null;
  var total = 0, inside = 0;
  for (var i = 0; i < gray.length; i++) {
    total += gray[i];
  }
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      inside += gray[y * width + x];
    }
  }
  final outsideMean = (total - inside) / outsideN;
  if (outsideMean == 0) return null;
  return (inside / insideN) / outsideMean;
}

/// True if every framing landmark is visible and inside the image margins.
bool framingOk(List<Landmark> landmarks, double visibilityMin, double margin) {
  for (final i in framingLandmarks) {
    final p = landmarks[i];
    if (!(p.v >= visibilityMin) ||
        !(p.x >= margin && p.x <= 1 - margin) ||
        !(p.y >= margin && p.y <= 1 - margin)) {
      return false;
    }
  }
  return true;
}

/// Left-side landmark of each joint name of `framing.joints`; the right side is the next one.
const framingJoints = {
  'shoulder': 11,
  'elbow': 13,
  'wrist': 15,
  'hip': 23,
  'knee': 25,
  'ankle': 27,
};

/// What an exercise and a view need from the image, and what is lacking.
class Framing {
  const Framing(this.missing, this.offCentre);

  /// Joints hidden or outside the margins, in the order of the config.
  final List<String> missing;

  /// Every missing joint is seen, but beyond the left or right margin.
  final bool offCentre;

  bool get ok => missing.isEmpty;
}

/// M10: framing for one exercise and view; null when the config does not describe it.
/// From the side one complete side is enough (the far one is naturally hidden), from the
/// front both are needed. Mirror of `framing` in `lab/posecoach/quality.py`.
Framing? framingFor(
  List<Landmark> landmarks,
  String exercise,
  String view,
  Thresholds t,
) {
  final config = t.data['framing'] as Map<String, dynamic>;
  final views = (config['joints'] as Map)[exercise] as Map?;
  final names = (views?[view] as List?)?.cast<String>();
  if (names == null) return null;
  final vmin = t.visibilityMin, margin = t.value('quality', 'framing_margin');
  bool within(double c) => c >= margin && c <= 1 - margin;
  List<(String, Landmark)> lacking(int side) => [
    for (final name in names)
      if (landmarks[framingJoints[name]! + side] case final p
          when !(p.v >= vmin && within(p.x) && within(p.y)))
        (name, p),
  ];
  final left = lacking(0), right = lacking(1);
  final chosen = (config['sides'] as Map)[view] == 1
      ? (right.length < left.length ? right : left)
      : [...left, ...right];
  final absent = {for (final (name, _) in chosen) name};
  return Framing(
    [
      for (final name in names)
        if (absent.contains(name)) name,
    ],
    chosen.isNotEmpty && chosen.every((m) => m.$2.v >= vmin && within(m.$2.y)),
  );
}

/// Which part of the body is out of the image, and what to do about it; null when framed.
String? framingAdvice(Framing? framing) {
  if (framing == null || framing.ok) return null;
  final m = framing.missing.toSet();
  if (framing.offCentre) {
    return 'Recentrez-vous : vous touchez le bord de l’image.';
  }
  final feet = m.contains('ankle') || m.contains('knee');
  final arms = m.contains('elbow') || m.contains('wrist');
  if (feet && !m.contains('shoulder') && !arms) {
    return m.contains('hip')
        ? 'Reculez : jambes hors champ.'
        : 'Reculez : pieds hors champ.';
  }
  if (arms && !m.contains('shoulder') && !feet) {
    return 'Montrez vos coudes et poignets.';
  }
  if (m.length == 1 && m.contains('shoulder')) {
    return 'Reculez : épaules hors champ.';
  }
  return 'Reculez : le corps entier doit être dans l’image.';
}

/// One sentence with a cause and an action, or null when the image is fine.
/// With [framing], the framing asked is the one of the exercise and the view.
String? qualityAdvice(
  FrameQuality? quality,
  Thresholds thresholds, {
  Framing? framing,
}) {
  if (quality == null) return null;
  if (quality.brightness < thresholds.value('quality', 'brightness_min')) {
    return 'Trop sombre : allumez la lumière ou tournez-vous vers elle.';
  }
  if (quality.sharpness < thresholds.value('quality', 'sharpness_min')) {
    return 'Image floue : essuyez l’objectif et posez le téléphone.';
  }
  if (quality.subjectRatio case final r?
      when r < thresholds.value('quality', 'backlight_ratio')) {
    return 'Contre-jour : la lumière vient de derrière vous. '
        'Placez la fenêtre derrière le téléphone.';
  }
  if (framing != null) return framingAdvice(framing);
  if (!quality.framingOk) {
    return 'Reculez : le corps entier doit être dans l’image.';
  }
  return null;
}
