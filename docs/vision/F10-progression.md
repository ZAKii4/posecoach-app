# F10 — Progression adaptative

Lot 3 de l'étude de l'existant. Fitbod augmente la charge ou
les répétitions quand les séries sont finies sans difficulté, et Freeletics adapte le plan au ressenti ;
PoseCoach propose l'objectif de la séance suivante à partir de ce qu'il a **mesuré** (séries, perte de vitesse).
Ce n'est pas un concept de vision : il exploite les mesures de vision dans la durée.

## Brainstorming

| Option | Pour | Contre | Choix |
|---|---|---|---|
| Modèle appris (comme Fitbod) | personnalisé | il faudrait beaucoup de séances : aucune donnée | non |
| Ressenti déclaré (comme Freeletics) | simple | subjectif ; l'app mesure déjà la fatigue | non |
| **Règle de surcharge progressive sur les mesures** | explicable en une phrase ; testable | grossière | **oui** |

## Règle

Sur la séance la plus récente du même exercice :
- chaque série à l'objectif et pas d'alerte de fatigue (perte de vitesse maximale < `fatigue.vl_alert_pct`,
  30 %) → objectif + `progression.step_reps` (2) ;
- une série manquée, ou une alerte de fatigue → même objectif ; manqué deux séances de suite → objectif − 2 ;
- séance libre → sa meilleure série ;
- toujours entre `min_reps` (5) et `max_reps` (20).

**Exemple** : 3 séries de 8 réussies, perte de vitesse maximale 12 % → « Suggestion : 10 par série — Objectif
de 8 atteint à chaque série (8 · 8 · 8), sans fatigue : 2 de plus. »

## Réalisation

- `app/lib/session/progression.dart` (`suggest`) ; carte « Suggestion » sur l'accueil avec un bouton
  « Utiliser », recalculée au retour de chaque séance ; la liste des objectifs accepte toute valeur suggérée.
- Tests : 6 de règle, 1 d'écran.

## Limites

- Le pas et les bornes ne sont pas réglés sur des données ; la règle ne regarde que la dernière (ou les deux
  dernières) séances.
- La perte de vitesse dépend du compteur et du filtrage : une série mal suivie peut fausser la suggestion.
