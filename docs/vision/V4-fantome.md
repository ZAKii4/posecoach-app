# V4 — Fantôme : votre meilleure répétition en surimpression

## Brainstorming
**Problème.** Un conseil écrit (« descendez plus bas ») est abstrait. Voir son propre squelette de la meilleure répétition
superposé à la répétition en cours est immédiat.

**Concept (normalisation de pose par similitude).** Un squelette enregistré à une distance de caméra et une position données
ne se superpose pas à la personne actuelle. On le ramène dans un repère propre au corps : origine = milieu des hanches,
unité = longueur du tronc (distance milieu des épaules - milieu des hanches). `u = (x − x_hanches) / tronc`, de même pour y.
Pour l'afficher on fait l'opération inverse avec les hanches et le tronc de la personne **actuelle** : le fantôme prend sa
taille et sa position.

**Exemple chiffré.** Référence : hanches (500, 600), tronc 200 px, genou (540, 800) → `u = (0,2 ; 1,0)`. Personne actuelle :
hanches (300, 400), tronc 100 px → genou fantôme en `(300 + 0,2×100 ; 400 + 1,0×100) = (320, 500)`.

**Synchronisation.** Le fantôme doit être à la même phase que la personne : on choisit l'image de référence dont l'angle de
comptage (genou ou coude) est le plus proche de l'angle actuel, **dans la bonne moitié** (descente ou montée, selon l'état
du compteur ; sinon le même angle apparaît deux fois).

| Option | Pour | Contre |
|---|---|---|
| A. Phase par angle + moitié descente/montée (choisie) | pas de temps à aligner, suit votre rythme, simple | dépend de la qualité de l'angle |
| B. Phase par temps normalisé | simple | le fantôme avance à son propre rythme, pas au vôtre |
| C. DTW en direct | précis | coûteux et inutile pour un affichage |

**Quelle référence ?** La répétition comptée sans erreur de posture et la plus profonde de la séance (angle minimal le plus bas).
Aucun modèle externe : c'est **votre** meilleure répétition.

## Plan
- `lab/posecoach/ghost.py` : `normalize(frame, visibility_min)` → `Normalized(points, origin, scale)` ou None ;
  `place(points, origin, scale)` ; `pick(samples, angle, state)`.
- Tests d'abord : exemple chiffré ci-dessus (aller-retour exact), None sans tronc, bonne moitié, bas de la répétition.
- Port Dart `app/lib/core/ghost.dart`, tampon de 8 s d'images dans `SessionController`, meilleure répétition propre, champ
  `ghost` dans `SessionUpdate`, dessin translucide dans `SkeletonPainter`.
- Parité : points placés identiques à 1e-6 sur le scénario squat.
- Critère de fin : tests verts, parité. **Rendu visuel non vérifié sur l'iPhone** tant que vous ne l'avez pas essayé.

## Réalisation / Résultat
**Fait** : `lab/posecoach/ghost.py`, `app/lib/core/ghost.dart`, tampon de 8 s et meilleure répétition propre dans le
`SessionController`, dessin bleu translucide sous le squelette vert dans `SkeletonPainter`. 5 tests Python ; parité Dart
(normalisation, placement, choix de phase pour 4 états × 4 angles) ; test du contrôleur (aucun fantôme avant une répétition
propre, puis 33 points placés). Vérifié par mutation : sans la référence, le test échoue.

**Limites.** Le rendu **n'a pas été vérifié visuellement** (jamais lancé sur l'iPhone avec cette version) : à essayer.
Le fantôme n'existe qu'après une première répétition comptée sans erreur de posture. Pas de fantôme pour le jump squat
(le saut n'a pas de phase d'angle univoque). Aucune mesure de la justesse du fantôme sur de vraies vidéos : **à mesurer**.
