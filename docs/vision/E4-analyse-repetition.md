# E4 — Analyser une répétition : instants clés, trajet comparé, vitesse

## Intuition
Voir la répétition ne suffit pas pour la corriger : il faut savoir **où** regarder. La revue mène donc
directement aux instants utiles, et montre deux choses que l'œil estime mal : de combien les épaules
s'écartent de la bonne trajectoire, et à quelle vitesse on descend et on remonte.

## Deux façons d'apparier deux répétitions
| Appariement | Question posée | Utilisé pour |
|---|---|---|
| **au même angle** (`phaseTrack`) | « à flexion égale, le corps est-il placé pareil ? » | fantôme, trajet des épaules, « Écart max » |
| **au même avancement** (`align`) | « à mi-descente, étais-je aussi bas ? » | courbes d'angle et de vitesse, côte à côte |

Comparer deux *angles* au même angle donne zéro par construction. C'était le défaut de l'ancien « écart en
direct » : sur le scénario de test, il affichait 3° là où l'écart au même avancement est de 34°.

## Formules
- **Avancement** : pendant la descente, `u = (t − t₀) / (t_bas − t₀)` ; on prend l'image de la référence qui a le
  même `u`. Même chose pour la remontée. Exemple : descente de 1,6 s contre 0,8 s ; à t = 0,8 s, u = 0,5, donc
  l'image de référence est à 0,4 s.
- **Position des épaules** : `p = (épaules − chevilles) / longueur du tronc` (poignets pour les dips, qui eux ne
  bougent pas). Le décalage est `Δ = p − p_réf`, l'écart max est l'image où `√(Δx² + Δy²)` est le plus grand.
  Exemple : épaules à 90 px devant les chevilles, tronc de 180 px → x = 0,50. Référence à 0,38 → Δx = 0,12.
- **Vitesse de l'angle** : pente d'une parabole ajustée sur 11 images (Savitzky-Golay, concept 20). Une simple
  différence entre deux images amplifie le bruit : 1° d'erreur sur 0,04 s fait déjà 25 °/s.

## Choix de la fenêtre (simulé : 300 descentes de 80°, 0,8 à 1,6 s, horodatages à ± 4 ms)
| Images | Erreur, bruit 1° | Erreur, bruit 2° | Biais de la pointe, bruit 1° |
|---|---|---|---|
| 5 | 11,2 °/s | 22,2 °/s | +7,6 % |
| 9 | 5,7 °/s | 10,6 °/s | −0,5 % |
| **11** | **5,5 °/s** | **9,0 °/s** | **−2,7 %** |
| 15 | 9,0 °/s | 10,6 °/s | −6,2 % |

Trop court : le bruit passe. Trop long : la pointe est rabotée.

## Réalisation
`lab/posecoach/rep_analysis.py` et `app/lib/coaching/rep_analysis.dart` (parité à 1e-6 : angles, vitesses, trajet,
appariement, écart max), `app/lib/core/savgol.dart`, `app/lib/ui/review_analysis.dart`.

## Limites
- Le bruit réel de l'iPhone n'est pas exactement gaussien : la fenêtre vient d'une simulation.
- Aucun « bon » ou « mauvais » décalage n'est affiché : aucun seuil n'a été validé sur des données.
- La vitesse affichée sert à comprendre. La perte de vitesse (fatigue) garde sa propre mesure.
