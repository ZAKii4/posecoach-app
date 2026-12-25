/// R5: body zones coloured by the errors measured during the session (no guessed value).
///
/// A zone is judged by the share of checked attempts that carried its most frequent error:
/// below `heatmap.warn_rate` good, below `heatmap.bad_rate` warn, otherwise bad. A zone that no
/// rule could check (wrong view, wrong exercise, no checked attempt) is "unmeasured", never green.
library;

import '../core/thresholds.dart';
import 'session_controller.dart';

enum HeatLevel { good, warn, bad, unmeasured }

class HeatZone {
  const HeatZone(this.name, this.label, this.level, this.rate, this.codes);

  /// trunk, knees, elbows or feet.
  final String name, label;
  final HeatLevel level;

  /// Share of checked attempts with the zone's most frequent error; null if unmeasured.
  final double? rate;

  /// Error codes that were checked for this zone.
  final List<String> codes;
}

/// Error codes each zone can carry, for an exercise seen from a view.
List<String> zoneCodes(String zone, String exercise, String? view) =>
    switch (zone) {
      'trunk' when view == 'profil' && exercise != 'dips' => ['trunk'],
      'knees' when exercise != 'dips' => [
        'depth',
        if (view == 'face') 'knees_in',
      ],
      'elbows' when exercise == 'dips' => ['rom_bottom', 'rom_top'],
      'feet' when exercise == 'jump_squat' => ['landing_stiff'],
      _ => [],
    };

/// Short French names of the error codes, for the zone legend.
const errorShortLabels = {
  'depth': 'profondeur',
  'trunk': 'buste penché',
  'knees_in': 'genoux rentrés',
  'rom_top': 'bras pas tendus',
  'rom_bottom': 'pas assez bas',
  'landing_stiff': 'réception raide',
};

const heatZoneLabels = {
  'trunk': 'Dos et tronc',
  'knees': 'Genoux',
  'elbows': 'Coudes',
  'feet': 'Réception (pieds)',
};

List<HeatZone> heatZones(SessionSummary summary, Thresholds thresholds) {
  final checked = summary.attempts - summary.uncheckedReps;
  final warn = thresholds.value('heatmap', 'warn_rate');
  final bad = thresholds.value('heatmap', 'bad_rate');
  return [
    for (final MapEntry(key: name, value: label) in heatZoneLabels.entries)
      () {
        final codes = zoneCodes(name, summary.exercise, summary.view);
        if (codes.isEmpty || checked <= 0) {
          return HeatZone(name, label, HeatLevel.unmeasured, null, codes);
        }
        final worst = codes
            .map((c) => summary.errorCounts[c] ?? 0)
            .reduce((a, b) => a > b ? a : b);
        final rate = worst / checked;
        final level = rate < warn
            ? HeatLevel.good
            : rate < bad
            ? HeatLevel.warn
            : HeatLevel.bad;
        return HeatZone(name, label, level, rate, codes);
      }(),
  ];
}
