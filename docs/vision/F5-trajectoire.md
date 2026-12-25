# F5 — Trajectoire des épaules et des hanches

Lot 2 de l'étude de l'existant. Qwik VBT et Metric VBT
tracent le chemin de la barre ; sans barre, PoseCoach suit le **centre des épaules** (là où une barre serait
posée) et le **centre des hanches**.

## Brainstorming

| Option | Pour | Contre |
|---|---|---|
| Positions en pixels | direct | dépend de la distance au téléphone et de l'endroit où l'on se tient |
| **Positions relatives au milieu des chevilles, en longueurs de tronc** | invariant à la position et à l'échelle ; même unité que `hip_y`, `ankle_y` | il faut voir les chevilles |
| Origine = hanches (comme le fantôme V4) | toujours visible | ne montre plus le déplacement des hanches |
| Juger « bon / mauvais » avec un seuil | parlant | aucun seuil réglé sur des données : on mesure et on montre, on ne juge pas |

## Concept

Pour chaque image d'une répétition : p = (point − milieu des chevilles) / tronc, avec y vers le bas.
Sur le chemin d'une répétition : **Δx = max x − min x**, **Δy = max y − min y**, et **rapport = Δx / Δy**
(0 = trajet parfaitement vertical). Une image sans le point ou sans chevilles est sautée.

**Exemple chiffré** (test `test_worked_example_shoulders_go_down_0_9_and_forward_0_18`) : épaules qui
descendent de 0,9 tronc en avançant de 0,18 tronc → rapport **0,2**.

## Réalisation

- Mesures `hip_x`, `shoulder_x`, `ankle_x` ajoutées aux caractéristiques (Python et Dart, parité).
- `lab/posecoach/trajectory.py` (`rep_paths`) et `app/lib/coaching/trajectory.dart` (`repPaths`) ; la
  fixture de parité contient Δx, Δy, rapport et nombre de points des deux chemins de chaque répétition.
- Séance : le chemin des épaules de la dernière répétition est **dessiné en jaune** sur l'image, accroché aux
  chevilles actuelles ; « trajet 0.18 » sous le message ; bilan : rapport moyen.
- Tests : 4 Python (`tests/test_trajectory.py`) + 2 sur les mesures, 1 de séance (Dart).

## Résultat mesuré

Essai réel du 21/12 (une personne, profil, 5 squats) :

| Rép. | Épaules Δx | Épaules Δy | Rapport épaules | Hanches Δx | Hanches Δy | Rapport hanches |
|---|---|---|---|---|---|---|
| 1 | 0,21 | 1,18 | 0,18 | 0,29 | 0,81 | 0,36 |
| 2 | 0,15 | 1,14 | 0,13 | 0,21 | 0,83 | 0,26 |
| 3 | 0,18 | 1,21 | 0,15 | 0,20 | 0,82 | 0,24 |
| 4 | 0,19 | 1,14 | 0,17 | 0,19 | 0,78 | 0,25 |
| 5 | 0,26 | 1,07 | 0,24 | 0,17 | 0,69 | 0,24 |

Le trajet des épaules est plus vertical que celui des hanches, qui partent en arrière quand on s'assoit.
La 5e répétition, la plus courte (Δy 1,07), a le trajet d'épaules le moins vertical.

## Limites

- Un seul essai, une seule personne : aucune conclusion sur ce qu'est un « bon » rapport.
- De face, x mesure un déplacement latéral (gauche-droite), pas avant-arrière : le sens change avec la vue.
- La longueur du tronc est la plus longue vue depuis le début (comme pour `hip_y`) : si la personne
  s'approche, l'échelle change.
