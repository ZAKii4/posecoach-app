# F3 — Mode strict · F4 — Objectif, séries, repos, séries d'affilée

Lot 1 de l'étude de l'existant. Repmirror ne compte que
les répétitions propres ; Peloton Guide fixe des objectifs de répétitions et récompense les objectifs
atteints d'affilée (*Streaks*). Ce ne sont pas des concepts de vision : ils réutilisent les sorties du
compteur et des règles de posture.

## Brainstorming

| Question | Options | Choix et raison |
|---|---|---|
| Où décider qu'une répétition « compte » ? | dans le compteur (Python et Dart) ou dans la séance | **séance** (`SessionController`) : le compteur reste celui mesuré en parité, le mode strict n'est qu'une règle d'affichage |
| Strict = quoi ? | profondeur atteinte ; aucune erreur ; note de régularité | **comptée par le compteur et aucun conseil de posture** (`SessionRep.clean`) : c'est exactement ce que l'app dit à l'utilisateur |
| Que faire pendant le repos ? | compter quand même ; ne rien compter | **ne rien compter** : on bouge, on boit, on marche |
| Fatigue entre séries | continuer ; repartir à zéro | **repartir à zéro** : la perte de vitesse se mesure dans une série (comme Metric VBT) |
| Série d'affilée | séries consécutives à l'objectif | une série arrêtée avant l'objectif (« Série suivante ») casse la série d'affilée |

## Réalisation

- `WorkoutPlan(strict, targetReps, sets, restS)` ; valeurs par défaut dans `config/thresholds.json`
  (`workout` : 8 répétitions, 3 séries, 60 s), proposées sur l'écran d'accueil.
- `SessionController.endSet(t)` ferme la série (objectif atteint ou bouton) ; pendant le repos, aucune image
  n'est analysée ; à la reprise, le compteur et la fatigue sont remis à zéro.
- Écran : « 3 / 8 », « Série 2 / 3 », « Repos : 42 s », voix à la fin de chaque série et à la reprise ; après la
  dernière série, la séance se termine seule. Bilan : répétitions par série, objectif, séries d'affilée.
- Tests : `test/session/workout_test.dart` (4 tests) et 2 tests d'écran.

## Résultat mesuré

Sur le scénario de parité « squat » (3 tentatives : la 1re comptée mais avec « tronc » de profil, la 2e non
comptée, la 3e propre) : 2 comptées normalement, **1 en mode strict de profil**, 2 en mode strict de face.
Non essayé sur l'iPhone : **à vérifier**.

## Limites

- En mode strict, une règle de posture trop sévère fait perdre des répétitions : les seuils de posture doivent
  être réglés sur les données réelles avant de recommander ce mode.
- Le repos est compté à partir de la fin de la dernière répétition, pas d'un bouton.
