import 'dart:convert';

import 'package:flutter/services.dart';

/// Thresholds shared with the Python lab: `config/thresholds.json`.
class Thresholds {
  const Thresholds._(this.version, this.visibilityMin, this.data);

  /// Symbolic link to `config/thresholds.json`, so there is a single source of truth.
  static const assetPath = 'assets/thresholds.json';

  final int version;
  final double visibilityMin;
  final Map<String, dynamic> data;

  /// Numeric value of `section.key`.
  double value(String section, String key) =>
      ((data[section] as Map<String, dynamic>)[key] as num).toDouble();

  /// Text value of `section.key` (a choice such as `stabilizer.method`).
  String text(String section, String key) =>
      (data[section] as Map<String, dynamic>)[key] as String;

  /// The same thresholds with `section.key` replaced (comparisons and tests).
  Thresholds withValue(String section, String key, Object value) {
    final copy = jsonDecode(jsonEncode(data)) as Map<String, dynamic>;
    (copy[section] as Map<String, dynamic>)[key] = value;
    return Thresholds._(version, visibilityMin, copy);
  }

  static Thresholds parse(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    final version = data['version'];
    final visibility = data['visibility_min'];
    if (version is! int ||
        visibility is! num ||
        visibility < 0 ||
        visibility > 1) {
      throw const FormatException('thresholds: bad version or visibility_min');
    }
    return Thresholds._(version, visibility.toDouble(), data);
  }

  static Future<Thresholds> load() async =>
      parse(await rootBundle.loadString(assetPath));
}
