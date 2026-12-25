# 04 — Squelette en direct sur l'iPhone

## Intuition
La caméra produit un flux d'images. Chaque image passe par ML Kit, qui renvoie 33 points.
On les convertit en `PoseFrame` et on les dessine par-dessus l'aperçu. C'est une chaîne à la
cadence de son maillon le plus lent. Si une image arrive pendant qu'on traite la précédente,
on la jette : mieux vaut sauter une image que prendre du retard.

## Formules
- Débit : `fps = (N − 1) / (t_dernier − t_premier)`, avec `t` en secondes.
- Normalisation : `x = x_px / largeur`, `y = y_px / hauteur`, `z = z_px / largeur`.
- Budget : à 20 images/s, chaque image dispose de `1000 / 20 = 50 ms`.

## Exemple chiffré
Image portrait de 480 × 640. ML Kit place la hanche gauche en `(240, 320)` pixels :
`x = 240 / 480 = 0,5` et `y = 320 / 640 = 0,5`, le centre de l'image.
Trois images à 0, 40 000 et 80 000 µs : `fps = 2 / 0,08 = 25 images/s`.
Si une image coûte 70 ms et que la caméra en livre une toutes les 33 ms, deux sont jetées
pendant chaque traitement : on analyse une image sur trois, soit environ 10 images/s.

## Pièges
- **Rotation :** le plugin iOS ignore la rotation transmise. On bloque la capture en portrait
  pour qu'AVFoundation livre un tampon déjà droit.
- **Miroir :** avec la caméra frontale, le tampon est inversé et le modèle échangerait la
  gauche et la droite. On utilise la caméra arrière.
- **Mauvaise taille :** diviser par la taille de l'écran au lieu de celle du tampon décale le
  squelette.
- **Débit trompeur :** les images sans personne coûtent aussi du calcul. L'écran affiche donc
  deux débits : « analysées » et « avec pose » (celui qui compte pour F1).
- **Confiance :** ML Kit donne une « vraisemblance d'être dans l'image », MediaPipe une
  « visibilité ». Les deux vont de 0 à 1, mais ne sont pas identiques : le seuil
  `visibility_min` est à revérifier sur des CSV de l'iPhone.

## Une bonne question
**« Pourquoi vos coordonnées sont-elles normalisées, et pourquoi repassez-vous en pixels pour
les angles ? »**
La normalisation rend les points indépendants de la résolution. Mais `x` et `y` sont divisés
par deux nombres différents : sur une image 480 × 640, l'espace est étiré et un angle calculé
tel quel est faux. Exemple : un segment à 45° en pixels, `(100, 100)`, devient
`(0,208 ; 0,156)`, soit environ 37°. On multiplie donc par la largeur et la hauteur avant
tout angle.
