# F2 — Tempo et amplitude de chaque répétition

Lot 1 de l'étude de l'existant. Metric VBT, Qwik VBT et
Kemtai mesurent la durée et l'amplitude du mouvement ; PoseCoach le fait sans barre, sur l'angle du squelette.

## Brainstorming

| Option | Pour | Contre |
|---|---|---|
| Durée totale de la répétition | trivial | ne dit pas *où* le temps est passé |
| **Trois phases sur l'angle de comptage : descente, pause en bas, montée** | notation des coachs (« 3-1-1 ») ; réutilise la courbe déjà calculée | dépend de la fenêtre de l'événement |
| Phases sur la vitesse angulaire (signe de dθ/dt) | précis au changement de sens | sensible au bruit : il faudrait lisser, donc un seuil de plus |

Choix : trois phases sur l'angle, avec une **bande du bas** `tempo.bottom_band_deg` (5°) pour la pause.

## Concept

Sur la courbe de l'angle de comptage θ(t) d'une répétition (genou ; coude pour les dips), avec θmin son minimum :

- **pause en bas** = du premier au dernier échantillon où θ ≤ θmin + 5° ;
- **descente** = du plus haut point avant la pause jusqu'au début de la pause ;
- **montée** = de la fin de la pause jusqu'au plus haut point après ;
- **amplitude** = max(haut avant, haut après) − θmin.

Les trois phases font exactement le temps entre les deux hauts. Une image où l'articulation n'est pas visible
est sautée : aucune valeur n'est inventée.

**Exemple chiffré** (test `test_worked_example`) : genou de 170° à 80° en 1,6 s, entre 80° et 84° pendant
0,3 s, retour à 170° en 0,8 s → amplitude 90°, tempo **1,6-0,3-0,8**.

## Plan et réalisation

- `lab/posecoach/tempo.py` (`rep_tempo`) et `app/lib/coaching/tempo.dart` (`repTempo`, `notation`).
- Parité : `make_parity_fixtures.py` écrit `tempo` pour chaque répétition ; `parity_test.dart` compare à 1e-6.
- Séance : sous le message, « Amplitude 117° · tempo 0.5-0.0-0.6 s » (affiché, pas dit à voix haute) ;
  bilan : amplitude et tempo moyens des répétitions comptées.
- Tests : 6 Python (`tests/test_tempo.py`), 3 Dart (`test/coaching/tempo_test.dart`), 1 de séance.

## Résultat mesuré

Essai réel du 21/12 (une personne, profil, 5 squats) :

| Rép. | θmin | Amplitude | Tempo (s) |
|---|---|---|---|
| 1 | 48° | 119° | 0,48-0,04-0,72 |
| 2 | 49° | 114° | 0,44-0,16-0,60 |
| 3 | 47° | 120° | 0,48-0,16-0,68 |
| 4 | 48° | 117° | 0,52-0,04-0,64 |
| 5 | 53° | 115° | 0,45-0,12-0,72 |

Amplitude stable (114 à 120°), montée plus longue que la descente à chaque répétition.

## Limites

- La fenêtre est celle de l'événement du compteur : elle commence quand l'angle passe sous `angle_up − marge`
  et finit quand il y remonte. Le tout début de la descente et la fin de la montée sont donc **hors fenêtre** :
  les durées sont un peu sous-estimées, de la même façon pour chaque répétition (comparables entre elles).
- La pause dépend de la bande de 5° (non réglée sur des données).
- Non comparé à un chronométrage externe : **à mesurer** (par exemple sur une vidéo au ralenti).
