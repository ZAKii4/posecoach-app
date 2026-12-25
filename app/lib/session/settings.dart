/// Studio settings kept on the phone: voice coach verbosity and rate, countdown, HUD side,
/// whether the placement guide was seen. Choices come from `settings` in thresholds.json.
library;

import 'dart:convert';
import 'dart:io';

import '../coaching/voice_coach.dart';

enum Verbosity { minimal, standard, pro }

const verbosityLabels = {
  Verbosity.minimal: 'Minimal',
  Verbosity.standard: 'Standard',
  Verbosity.pro: 'Coach Pro',
};

const verbosityHelp = {
  Verbosity.minimal: 'Sécurité et posture seulement',
  Verbosity.standard: 'Tous les conseils, par priorité',
  Verbosity.pro: 'Tout, plus le tempo de chaque répétition',
};

/// Which coaching cues are spoken at a verbosity level (counting and set announcements are
/// always spoken: they are not cues).
bool cueAllowed(CueKind kind, Verbosity verbosity) => switch (verbosity) {
  Verbosity.minimal => kind == CueKind.safety || kind == CueKind.posture,
  Verbosity.standard || Verbosity.pro => true,
};

class AppSettings {
  const AppSettings({
    this.verbosity = Verbosity.standard,
    this.speechRate = 0.5,
    this.countdownS,
    this.hudLeft = true,
    this.onboarded = false,
    this.weeklyReps = 0,
    this.haptics = true,
    this.frontCamera = false,
  });

  /// Last camera used: the front one shows the screen to the person, like a mirror.
  final bool frontCamera;

  /// Vibrations during a session (rep, record, countdown, tempo guide).
  final bool haptics;

  /// Repetitions to reach over 7 rolling days; 0: no goal.
  final int weeklyReps;

  final Verbosity verbosity;
  final double speechRate;

  /// Null: `overlay.countdown_s` of the config.
  final int? countdownS;
  final bool hudLeft, onboarded;

  AppSettings copyWith({
    Verbosity? verbosity,
    double? speechRate,
    int? countdownS,
    bool? hudLeft,
    bool? onboarded,
    int? weeklyReps,
    bool? haptics,
    bool? frontCamera,
  }) => AppSettings(
    verbosity: verbosity ?? this.verbosity,
    speechRate: speechRate ?? this.speechRate,
    countdownS: countdownS ?? this.countdownS,
    hudLeft: hudLeft ?? this.hudLeft,
    onboarded: onboarded ?? this.onboarded,
    weeklyReps: weeklyReps ?? this.weeklyReps,
    haptics: haptics ?? this.haptics,
    frontCamera: frontCamera ?? this.frontCamera,
  );

  Map<String, dynamic> toJson() => {
    'verbosity': verbosity.name,
    'speech_rate': speechRate,
    'countdown_s': countdownS,
    'hud_left': hudLeft,
    'onboarded': onboarded,
    'weekly_reps': weeklyReps,
    'haptics': haptics,
    'front_camera': frontCamera,
  };

  /// Unknown or damaged values fall back to the defaults, one by one.
  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
    verbosity: Verbosity.values.firstWhere(
      (v) => v.name == j['verbosity'],
      orElse: () => Verbosity.standard,
    ),
    speechRate: (j['speech_rate'] as num?)?.toDouble() ?? 0.5,
    countdownS: (j['countdown_s'] as num?)?.round(),
    hudLeft: j['hud_left'] as bool? ?? true,
    onboarded: j['onboarded'] as bool? ?? false,
    weeklyReps: (j['weekly_reps'] as num?)?.round() ?? 0,
    haptics: j['haptics'] as bool? ?? true,
    frontCamera: j['front_camera'] as bool? ?? false,
  );
}

abstract class SettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([this.settings = const AppSettings()]);
  AppSettings settings;
  @override
  Future<AppSettings> load() async => settings;
  @override
  Future<void> save(AppSettings value) async => settings = value;
}

class FileSettingsStore implements SettingsStore {
  FileSettingsStore(this.file);
  final File file;

  @override
  Future<AppSettings> load() async {
    try {
      if (!await file.exists()) return const AppSettings();
      return AppSettings.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on Object {
      return const AppSettings();
    }
  }

  /// Atomic: written beside, then renamed over the old one.
  @override
  Future<void> save(AppSettings settings) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await tmp.rename(file.path);
  }
}
