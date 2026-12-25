# 19 — Contrôle gestuel mains libres (R2)

## Intuition
À 3 m du téléphone, aller toucher l'écran coupe la séance. Le squelette suffit pour une
commande : **lever les deux mains au-dessus de la tête et tenir 1,5 s**. Le geste est rare
pendant un squat, des dips ou un jump squat (les bras restent devant ou sur les hanches), et la
tenue évite qu'un mouvement de passage déclenche l'action.

## Règle (pixels, y vers le bas)
- Tête : nez (0), sinon moyenne des oreilles (7, 8), sinon milieu des épaules.
- Échelle : longueur du tronc (hanches → épaules).
- Actif si les deux poignets (15, 16) sont visibles et au-dessus de
  `y_tête − head_margin × tronc` (`head_margin` = 0,15).
- Déclenché après `hold_s` = 1,5 s de tenue continue. Un trou de plus de `gap_s` = 0,5 s, ou
  une main qui redescend, remet la tenue à zéro. Après déclenchement : `cooldown_s` = 3 s de pause.
- Un poignet non visible = pas de geste (jamais de position devinée).

## Exemple chiffré
Image 720 × 1280, tronc de 320 px, nez à y = 256 px : les deux poignets doivent être au-dessus
de 256 − 0,15 × 320 = **208 px**. À 30 images/s, il faut 45 images consécutives ; l'anneau du
HUD montre la progression 0 → 1.

## Mesures (exécutées)
- Essais réels (une personne, 536 images de squat) : **0 déclenchement**.
- Parité Python/Dart sur une séquence scriptée (bas, haut 2 s, trou, poignet caché, pause, haut) :
  2 déclenchements, mêmes états image par image (`app/test/core/cv_modules_parity_test.dart`).

## Limites
Non mesuré encore sur une vraie personne qui fait le geste devant l'iPhone : à vérifier au
tournage (taux de réussite et délai). Les bras levés d'un étirement entre deux séries peuvent le
déclencher : la pause de 3 s et la tenue de 1,5 s le rendent peu probable, à vérifier.
