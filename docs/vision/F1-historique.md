# F1 — Historique des séances et progression

Lot 1 de l'étude de l'existant. Fitbod, Kemtai et Metric
gardent les séances et montrent la progression. Ce n'est pas un concept de vision : c'est ce qui donne un
sens aux chiffres de vision dans la durée.

## Brainstorming

| Question | Options | Choix et raison |
|---|---|---|
| Où stocker ? | serveur ; base SQLite ; fichier JSON | **un fichier `history.jsonl` sur l'iPhone** (une ligne par séance) : sans réseau, sans nouvelle dépendance, lisible à la main |
| Quoi stocker ? | les squelettes ; le bilan | **les chiffres du bilan seulement** (date, exercice, vue, répétitions, séries, amplitude, tempo, régularité, saut, perte de vitesse, erreur principale) : aucune image, aucun squelette, aucun nom |
| Ligne abîmée ? | tout refuser ; deviner | **la sauter** : jamais de valeur inventée |
| Séance vide ? | la garder | **ne pas la garder** si aucune tentative |

## Réalisation

- `app/lib/session/history.dart` : `HistoryEntry` (JSON aller-retour), `FileHistoryStore`, `recordsOf`
  (records par exercice : séances, répétitions max, meilleure régularité, meilleur saut), `newestFirst`.
- Fin de séance : le bilan est ajouté au fichier (une écriture ratée ne bloque pas le bilan).
- Écran « Historique et progression » depuis l'accueil : records, courbe des répétitions par séance, liste des
  séances (séries, mode strict, amplitude, tempo, régularité, saut, conseil principal).
- Tests : 5 de logique (`test/session/history_test.dart`), 1 d'écran (séance rejouée → historique).

## Résultat

Vérifié par les tests : une séance rejouée (scénario de parité squat, 2 répétitions) est enregistrée puis
affichée avec son record. Sur l'iPhone : **à vérifier**.

## Limites

- L'historique reste sur le téléphone : il disparaît si l'app est supprimée. Pas d'export pour l'instant.
- La courbe montre les répétitions par séance ; les autres mesures sont dans la liste.
