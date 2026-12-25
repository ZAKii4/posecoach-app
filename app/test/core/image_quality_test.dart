import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/image_quality.dart';
import 'package:posecoach/core/model.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  final fixture =
      jsonDecode(File('test/fixtures/parity.json').readAsStringSync()) as Map;
  final thresholds = Thresholds.parse(
    File('assets/thresholds.json').readAsStringSync(),
  );
  final image = fixture['image'] as Map;
  final width = image['width'] as int, height = image['height'] as int;
  final bytes = Uint8List.fromList((image['bgra'] as List).cast<int>());
  final gray = grayFromBgra(
    bytes,
    width,
    height,
    image['bytes_per_row'] as int,
  );

  test('gray level is identical to OpenCV, padding ignored', () {
    expect(gray.toList(), (image['gray'] as List).cast<int>());
  });

  test('brightness and sharpness match Python (1e-6)', () {
    expect(brightness(gray), closeTo(image['brightness'] as num, 1e-6));
    expect(
      sharpness(gray, width, height),
      closeTo(image['sharpness'] as num, 1e-6),
    );
  });

  test('worked example: one black pixel among white ones', () {
    final g = Uint8List.fromList([255, 255, 255, 255, 0, 255, 255, 255, 255]);
    // Laplacian 1020 at the centre, -255 next to it (reflected borders), 0 at the corners.
    expect(sharpness(g, 3, 3), greaterThan(0));
    expect(sharpness(Uint8List.fromList(List.filled(9, 80)), 3, 3), 0);
  });

  test('framing matches Python on squat images', () {
    final frames = (fixture['scenarios'] as Map)['squat']['frames'] as List;
    for (final c in image['framing'] as List) {
      final row = frames.firstWhere((r) => r[0] == c['t']) as List;
      final landmarks = [
        for (final p in row[1] as List)
          Landmark(
            (p[0] as num).toDouble(),
            (p[1] as num).toDouble(),
            0,
            (p[2] as num).toDouble(),
          ),
      ];
      expect(
        framingOk(
          landmarks,
          thresholds.visibilityMin,
          thresholds.value('quality', 'framing_margin'),
        ),
        c['ok'],
        reason: 't ${c['t']}',
      );
    }
  });

  test('advice names the cause, darkest first', () {
    expect(qualityAdvice(null, thresholds), isNull);
    expect(
      qualityAdvice(const FrameQuality(200, 1000, true), thresholds),
      isNull,
    );
    expect(
      qualityAdvice(const FrameQuality(10, 1, false), thresholds),
      contains('sombre'),
    );
    expect(
      qualityAdvice(const FrameQuality(200, 1, false), thresholds),
      contains('floue'),
    );
    expect(
      qualityAdvice(const FrameQuality(200, 1000, false), thresholds),
      contains('Reculez'),
    );
  });

  test('backlight ratio matches Python (1e-9)', () {
    for (final c in image['subject'] as List) {
      final box = (c['box'] as List).cast<num>();
      final lms = [
        for (var i = 0; i < 33; i++)
          i == 11
              ? Landmark(box[0].toDouble(), box[1].toDouble(), 0, 0.9)
              : i == 28
              ? Landmark(box[2].toDouble(), box[3].toDouble(), 0, 0.9)
              : const Landmark(0.5, 0.5, 0, 0.1),
      ];
      final r = subjectRatio(
        gray,
        width,
        height,
        lms,
        thresholds.visibilityMin,
      );
      final expected = c['ratio'] as num?;
      if (expected == null) {
        expect(r, isNull);
      } else {
        expect(r, closeTo(expected, 1e-9));
      }
    }
  });

  test('a backlit person gets the backlight advice', () {
    final limit = thresholds.value('quality', 'backlight_ratio');
    final dark = FrameQuality(200, 500, true, limit * 0.5);
    expect(qualityAdvice(dark, thresholds), contains('Contre-jour'));
    expect(
      qualityAdvice(FrameQuality(200, 500, true, limit * 1.5), thresholds),
      isNull,
    );
    expect(
      qualityAdvice(const FrameQuality(200, 500, true), thresholds),
      isNull,
    );
  });

  test('framing per exercise and view matches Python', () {
    final cases = fixture['framing'] as List;
    expect(cases.length, greaterThan(50));
    for (final c in cases) {
      final r = framingFor(
        [
          for (final p in c['points'] as List)
            Landmark(
              (p[0] as num).toDouble(),
              (p[1] as num).toDouble(),
              0,
              (p[2] as num).toDouble(),
            ),
        ],
        c['exercise'] as String,
        c['view'] as String,
        thresholds,
      );
      final reason = '${c['name']} ${c['exercise']} ${c['view']}';
      expect(r?.missing, c['missing'], reason: reason);
      expect(r?.offCentre, c['off_centre'], reason: reason);
    }
  });

  test('framing advice names the missing part of the body', () {
    String? say(List<String> missing, {bool off = false}) =>
        framingAdvice(Framing(missing, off));
    expect(framingAdvice(null), isNull);
    expect(say(const []), isNull);
    expect(say(const ['ankle']), contains('pieds hors champ'));
    expect(say(const ['hip', 'knee', 'ankle']), contains('jambes'));
    expect(say(const ['wrist']), contains('coudes et poignets'));
    expect(say(const ['shoulder']), contains('épaules'));
    expect(say(const ['shoulder', 'ankle']), contains('corps entier'));
    expect(say(const ['knee'], off: true), contains('Recentrez-vous'));
  });

  test('a good profile silences the general framing advice', () {
    const refused = FrameQuality(200, 1000, false);
    expect(
      qualityAdvice(refused, thresholds, framing: const Framing([], false)),
      isNull,
    );
  });
}
