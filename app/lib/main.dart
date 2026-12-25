import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:path_provider/path_provider.dart';

import 'core/thresholds.dart';
import 'recognition/exercise_classifier.dart';
import 'session/emergency_contact.dart';
import 'session/custom_circuit.dart';
import 'session/history.dart';
import 'session/settings.dart';
import 'session/test_results.dart';
import 'ui/home_screen.dart';
import 'ui/jury_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final thresholds = await Thresholds.load();
  // A6: a model that does not match the app hides "Détection auto" instead of crashing.
  ExerciseModel? model;
  try {
    model = ExerciseModel.parse(
      await rootBundle.loadString('assets/exercise_classifier.json'),
    );
  } on Object {
    model = null;
  }
  final documents = await getApplicationDocumentsDirectory();
  final history = FileHistoryStore(File('${documents.path}/history.jsonl'));
  final contacts = FileContactStore(File('${documents.path}/contact.json'));
  final circuits = FileCircuitStore(File('${documents.path}/circuit.json'));
  final settings = FileSettingsStore(File('${documents.path}/settings.json'));
  runApp(
    MaterialApp(
      title: 'PoseCoach',
      theme: Studio.theme(),
      home: HomeScreen(
        thresholds: thresholds,
        history: history,
        tests: FileTestResultStore(File('${documents.path}/tests.jsonl')),
        contacts: contacts,
        circuits: circuits,
        settings: settings,
        exportCsv: (csv) async {
          final folder = Directory('${documents.path}/exports');
          await folder.create(recursive: true);
          final stamp = DateTime.now()
              .toIso8601String()
              .substring(0, 19)
              .replaceAll(':', '-');
          final name = 'historique_$stamp.csv';
          await File('${folder.path}/$name').writeAsString(csv, flush: true);
          return 'Fichiers > PoseCoach > exports > $name';
        },
        model: model,
        jury: () => JuryScreen(thresholds: thresholds, folder: documents),
      ),
    ),
  );
}
