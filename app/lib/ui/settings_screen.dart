/// Studio settings: coach verbosity, speech rate, countdown, HUD side, emergency contact and
/// the placement guide. Every change is saved at once.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/thresholds.dart';
import '../session/emergency_contact.dart';
import '../platform/voice.dart';
import '../session/settings.dart';
import 'onboarding_screen.dart';
import 'studio_widgets.dart';
import 'theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.thresholds,
    required this.store,
    this.contacts,
    this.voiceFor,
  });

  /// The coach voice at a given rate, for "Écouter"; null: the system voice.
  final Voice Function(double rate)? voiceFor;

  final Thresholds thresholds;
  final SettingsStore store;
  final ContactStore? contacts;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings? _settings;
  final _number = TextEditingController();
  String? _contactMessage;

  Map<String, dynamic> get _choices =>
      widget.thresholds.data['settings'] as Map<String, dynamic>;

  @override
  void initState() {
    super.initState();
    widget.store.load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
    widget.contacts?.load().then((n) {
      if (mounted && n != null) _number.text = n;
    });
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _set(AppSettings next) async {
    HapticFeedback.selectionClick();
    setState(() => _settings = next);
    await widget.store.save(next);
  }

  Future<void> _saveContact() async {
    final contacts = widget.contacts;
    if (contacts == null) return;
    final number = normalizeNumber(_number.text);
    if (number == null) {
      setState(() => _contactMessage = 'Numéro non reconnu.');
      return;
    }
    await contacts.save(number);
    if (mounted) setState(() => _contactMessage = 'Contact enregistré.');
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        letterSpacing: 0.8,
        color: Studio.muted,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    final defaultCountdown = widget.thresholds
        .value('overlay', 'countdown_s')
        .round();
    final rates = (_choices['speech_rates'] as List).cast<num>();
    final rateNames = ['Lent', 'Normal', 'Rapide'];
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                _label('Coach vocal'),
                SegmentedButton<Verbosity>(
                  showSelectedIcon: false,
                  segments: [
                    for (final v in Verbosity.values)
                      ButtonSegment(value: v, label: Text(verbosityLabels[v]!)),
                  ],
                  selected: {s.verbosity},
                  onSelectionChanged: (v) =>
                      _set(s.copyWith(verbosity: v.first)),
                ),
                const SizedBox(height: 6),
                Text(
                  verbosityHelp[s.verbosity]!,
                  style: const TextStyle(color: Studio.muted),
                ),
                _label('Débit de la voix'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < rates.length; i++)
                      ChoiceChip(
                        label: Text(
                          rates.length == rateNames.length
                              ? rateNames[i]
                              : '${rates[i]}',
                        ),
                        selected: s.speechRate == rates[i].toDouble(),
                        onSelected: (_) =>
                            _set(s.copyWith(speechRate: rates[i].toDouble())),
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      final voice =
                          (widget.voiceFor ?? (r) => SystemVoice(rate: r))(
                            s.speechRate,
                          );
                      voice.speak('Descendez plus bas. Bien ! Tempo 2, 0, 1.');
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Écouter'),
                  ),
                ),
                _label('Compte à rebours avant de commencer'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final n
                        in (_choices['countdown_s'] as List).cast<num>())
                      ChoiceChip(
                        label: Text('${n.round()} s'),
                        selected:
                            (s.countdownS ?? defaultCountdown) == n.round(),
                        onSelected: (_) =>
                            _set(s.copyWith(countdownS: n.round())),
                      ),
                  ],
                ),
                _label('Objectif sur 7 jours'),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final n
                        in (_choices['weekly_reps'] as List).cast<num>())
                      ChoiceChip(
                        label: Text(n == 0 ? 'Aucun' : '${n.round()} rép.'),
                        selected: s.weeklyReps == n.round(),
                        onSelected: (_) =>
                            _set(s.copyWith(weeklyReps: n.round())),
                      ),
                  ],
                ),
                _label('Affichage'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Compteur à gauche'),
                  subtitle: const Text(
                    'La jauge de profondeur se place de l’autre côté',
                  ),
                  value: s.hudLeft,
                  onChanged: (v) => _set(s.copyWith(hudLeft: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Caméra avant (miroir)'),
                  subtitle: const Text(
                    'Vous voyez l’écran pendant l’exercice. L’analyse est la '
                    'même : gauche et droite sont remises à l’endroit.',
                  ),
                  value: s.frontCamera,
                  onChanged: (v) => _set(s.copyWith(frontCamera: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Vibrations'),
                  subtitle: const Text(
                    'Répétition comptée, record, compte à rebours, tempo',
                  ),
                  value: s.haptics,
                  onChanged: (v) => _set(s.copyWith(haptics: v)),
                ),
                if (widget.contacts != null) ...[
                  _label('Contact d’urgence'),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _number,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Numéro (reste sur ce téléphone)',
                          ),
                          onSubmitted: (_) => _saveContact(),
                        ),
                      ),
                      TextButton(
                        onPressed: _saveContact,
                        child: const Text('Enregistrer'),
                      ),
                    ],
                  ),
                  if (_contactMessage case final m?)
                    Text(m, style: const TextStyle(color: Studio.muted)),
                ],
                _label('Confidentialité'),
                const StudioCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.lock_outline_rounded, color: Studio.good),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Aucune image de la caméra n’est enregistrée ni '
                              'envoyée.',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 8),
                      Text(
                        'L’app fonctionne sans réseau et n’envoie rien. Le '
                        'composant ML Kit de Google, qui lit le squelette, '
                        'analyse l’image sur le téléphone mais peut envoyer à '
                        'Google des mesures techniques (modèle du téléphone, '
                        'durées, erreurs), jamais d’image ni de squelette ; le '
                        'mode avion l’empêche. L’appel téléphonique d’urgence '
                        'de la Surveillance sort aussi du téléphone. Sur ce '
                        'téléphone seulement : historique des '
                        'séances, résultats des tests, réglages, contact d’urgence, '
                        'et les '
                        'enregistrements du Labo (coordonnées du squelette, '
                        'jamais d’image).',
                        style: TextStyle(color: Studio.muted),
                      ),
                    ],
                  ),
                ),
                _label('Guide'),
                StudioCard(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (context) => OnboardingScreen(
                        onDone: () {
                          _set(s.copyWith(onboarded: true));
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.phone_iphone_rounded, color: Studio.accent),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text('Comment poser l’iPhone à 3 m (3 étapes)'),
                      ),
                      Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
