/// B3 "Mode démo (jury)": replays, through the real coach, a recording made with the app
/// (Labo) or copied into its Documents folder with the Files app. Nothing is bundled in the
/// app: recordings stay out of Git (no personal data in the repository).
library;

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../platform/voice.dart';
import '../replay/csv_source.dart';
import '../session/frame_source.dart';
import 'session_screen.dart' show SessionScreen, exerciseLabels;
import 'circuit_screen.dart' show exerciseColours;
import 'studio_widgets.dart';
import 'theme.dart';

class JuryRecording {
  const JuryRecording(
    this.csv,
    this.exercise,
    this.view,
    this.width,
    this.height,
  );
  final File csv;
  final String exercise, view;
  final int width, height;
}

/// Recordings of a coached exercise that have their context JSON next to them.
Future<List<JuryRecording>> findRecordings(Directory folder) async {
  if (!folder.existsSync()) return const [];
  final out = <JuryRecording>[];
  final files = folder.listSync().whereType<File>().toList()
    ..sort((a, b) => b.path.compareTo(a.path));
  for (final csv in files.where((f) => f.path.endsWith('.csv'))) {
    final json = File('${csv.path.substring(0, csv.path.length - 4)}.json');
    if (!json.existsSync()) continue;
    try {
      final c = jsonDecode(await json.readAsString()) as Map<String, dynamic>;
      final exercise = c['exercise'] as String;
      if (!exerciseLabels.containsKey(exercise)) continue;
      out.add(
        JuryRecording(
          csv,
          exercise,
          c['view'] as String? ?? 'profil',
          (c['width'] as num).toInt(),
          (c['height'] as num).toInt(),
        ),
      );
    } on Object {
      continue; // an unreadable context is skipped, never guessed
    }
  }
  return out;
}

class JuryScreen extends StatefulWidget {
  const JuryScreen({
    super.key,
    required this.thresholds,
    required this.folder,
    this.voice,
    this.speed = 1,
  });

  final Thresholds thresholds;
  final Directory folder;
  final Voice? voice;

  /// 1: real time (tests pass a large value).
  final double speed;

  @override
  State<JuryScreen> createState() => _JuryScreenState();
}

class _JuryScreenState extends State<JuryScreen> {
  late final Future<List<JuryRecording>> _recordings = findRecordings(
    widget.folder,
  );

  Future<void> _play(JuryRecording r) async {
    final frames = decodeRecording(
      await r.csv.readAsString(),
      width: r.width,
      height: r.height,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionScreen(
          thresholds: widget.thresholds,
          exercise: r.exercise,
          view: r.view,
          source: ReplaySource(frames, speed: widget.speed),
          voice: widget.voice ?? SystemVoice(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mode démo (jury)')),
    body: FutureBuilder<List<JuryRecording>>(
      future: _recordings,
      builder: (context, snapshot) {
        final list = snapshot.data;
        if (list == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (list.isEmpty) {
          return const SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: EmptyState(
              icon: Icons.video_library_outlined,
              text:
                  'Aucun enregistrement. Enregistrez une série dans Labo, ou copiez un '
                  'fichier .csv et son .json dans Fichiers > PoseCoach.',
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Un vrai squelette enregistré, rejoué en temps réel dans le coach : '
              'comptage, conseils, voix et bilan.',
              style: TextStyle(color: Studio.muted),
            ),
            const SizedBox(height: 12),
            for (final r in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: StudioCard(
                  onTap: () => _play(r),
                  child: Row(
                    children: [
                      Icon(
                        Icons.play_circle_fill_rounded,
                        size: 40,
                        color: exerciseColours[r.exercise] ?? Studio.accent,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${exerciseLabels[r.exercise] ?? r.exercise} · ${r.view}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              r.csv.uri.pathSegments.last,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Studio.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
