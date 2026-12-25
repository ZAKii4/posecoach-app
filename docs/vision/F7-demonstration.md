# F7 — Démonstration animée de chaque exercice

Lot 2 de l'étude de l'existant. Peloton Guide propose un
glossaire de démonstrations (*Movement Details*) ; PoseCoach anime un squelette de référence, construit à partir
d'un modèle cinématique et **noté parfait par les propres modules de l'app**.

## Brainstorming

| Option | Pour | Contre |
|---|---|---|
| Vidéo d'un coach | réaliste | droits, poids de l'app, et ce n'est pas le squelette que l'app regarde |
| Un enregistrement réel | vrai mouvement | met les données d'une personne dans l'app et dans Git : **exclu** |
| **Modèle cinématique (segments de longueur fixe, angles imposés)** | aucune donnée personnelle ; cibles lues dans `thresholds.json` ; vérifiable | mouvement stylisé |

## Concept

Un bonhomme de profil de segments fixes (tibia et cuisse 110 px, tronc 150 px, bras 75 px, avant-bras 70 px),
25 images/s, image 480 × 640. **Cinématique directe** : on impose les angles et on calcule les positions,
segment après segment (cheville → genou → hanche → épaule → coude → poignet ; pour les dips, des mains vers le
bas). Les cibles viennent de la configuration :
angle le plus bas = `angle_down − 15°` (squat 85°, dips 80°, jump squat 95°), buste à 60 % de `trunk_max`.
Le saut suit une **parabole** de 0,4 s : h = g·T²/8 = 0,196 m, soit 59 px (tronc de 150 px pour 0,5 m).

## Réalisation

- `app/lib/coaching/demo.dart` (`demoFrames`), `app/lib/ui/demo_screen.dart` (boucle, angle en direct,
  consignes chiffrées tirées des seuils) ; bouton « Voir la démonstration » sur l'accueil.
- Tests (`test/coaching/demo_test.dart`, 8) : chaque démonstration passe par le vrai `SessionController`.

## Résultat mesuré (par les modules de l'app sur la démonstration)

| Exercice | Comptées | Conseils | Angle le plus bas | Saut estimé | Vol estimé |
|---|---|---|---|---|---|
| Squat | 3 / 3 | aucun | 85,0° | — | — |
| Dips | 3 / 3 | aucun | 80,0° | — | — |
| Jump squat | 3 / 3 | aucun | 95,0° | **0,194 m** (vrai : 0,196) | **0,398 s** (vrai : 0,400) |

Régularité (V3) de répétitions identiques : 100 / 100.

**Bug trouvé en écrivant le test** : la première version du saut mettait 10 images en l'air, soit 11 intervalles
(0,44 s) pour une hauteur calculée sur 0,40 s ; l'app mesurait alors 0,228 m. C'était la démonstration qui
était fausse, pas l'app : corrigé (9 images en l'air).

## Limites

- Mouvement stylisé, de profil seulement ; aucune démonstration de face.
- Le bonhomme n'a ni épaisseur ni équilibre réel : il montre les angles cibles, pas une technique complète.
