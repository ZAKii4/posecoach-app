import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecoach/core/thresholds.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app asset is the shared config file', () async {
    final asset = await rootBundle.loadString(Thresholds.assetPath);
    expect(asset, File('../config/thresholds.json').readAsStringSync());
  });

  test('reads visibility_min', () {
    expect(
      Thresholds.parse('{"version": 2, "visibility_min": 0.4}').visibilityMin,
      0.4,
    );
  });

  test('rejects a missing or out-of-range visibility_min', () {
    expect(() => Thresholds.parse('{"version": 2}'), throwsFormatException);
    expect(
      () => Thresholds.parse('{"version": 2, "visibility_min": 1.5}'),
      throwsFormatException,
    );
    expect(
      () => Thresholds.parse('{"visibility_min": 0.5}'),
      throwsFormatException,
    );
  });
}
