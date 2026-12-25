# V5 — Contrôle de l'image pendant la séance (luminosité, netteté, cadrage)

## Brainstorming
**Problème.** Une pièce sombre, un objectif sale ou une personne coupée par le cadre dégradent la pose, puis le comptage,
sans que l'utilisateur sache pourquoi. Mieux vaut le dire tout de suite.

**Est-ce compatible avec la règle « squelette seul » ?** Oui : la conception prévoit déjà `PoseFrame.quality`
(`FrameQuality(brightness, sharpness, framingOk)`), calculé par M0 **avant** les modules. Les modules ne lisent que ce résumé.

**Concepts.**
- **Niveau de gris** (OpenCV 5.1, entiers) : `Y = (3735·B + 19235·G + 9798·R + 16384) >> 15` (≈ 0,114 B + 0,587 G + 0,299 R).
  Vérifié identique à `cv2.cvtColor` sur les 16,7 millions de couleurs (la formule « classique » en 14 bits diffère sur 11
  pixels sur 3 500 : on ne l'a pas prise).
- **Luminosité** = moyenne des niveaux de gris (0 noir, 255 blanc).
- **Netteté** = variance du Laplacien. Le Laplacien `L = I(x−1,y) + I(x+1,y) + I(x,y−1) + I(x,y+1) − 4·I(x,y)` répond aux
  bords ; une image floue a peu de bords nets, donc une faible variance. Bords de l'image : réflexion sans répétition
  (`BORDER_REFLECT_101` d'OpenCV).
- **Cadrage** = épaules, hanches, genoux et chevilles visibles et à plus de `framing_margin` du bord.

**Exemple chiffré.** Pixel noir (0) entouré de 4 blancs (255) : `L = 4×255 − 0 = 1020`. Zone uniforme : `L = 0`.
Damier net (figure M0) : netteté de plusieurs milliers ; le même flouté : beaucoup moins (voir `docs/figures/m0_qualite.png`).

| Option | Pour | Contre |
|---|---|---|
| A. Mêmes mesures qu'en Python (M0), toutes les `every_n_frames` images (choisie) | parité, coût borné | seuils réglés sur image synthétique, pas sur l'iPhone |
| B. Exposition de la caméra (métadonnées iOS) | gratuit | ne dit rien du flou ; pas accessible proprement depuis le plugin |
| C. Score de confiance de ML Kit seul | gratuit | ne dit pas **pourquoi** c'est mauvais |

**Choix : A.** Message à l'écran avec une cause et une action (« Trop sombre : allumez la lumière »).

## Plan
- Python : `to_gray(bgr)` dans `quality.py`.
- Dart `app/lib/core/image_quality.dart` : `grayFromBgra`, `brightness`, `sharpness`, `framingOk` ; parité avec OpenCV
  (gris exact à l'entier près, luminosité et netteté à 1e-6) sur une image aléatoire avec `bytesPerRow` rembourré.
- `PoseCamera` calcule `FrameQuality` toutes les `every_n_frames` images (réutilise la dernière entre-temps).
- `qualityAdvice(quality, thresholds)` → phrase ou null ; affichée dans l'écran de séance.
- Critère de fin : tests verts, parité. Seuils **non réglés pour l'iPhone** : à mesurer en conditions réelles.

## Réalisation / Résultat
**Fait** : `to_gray` dans `quality.py` ; `app/lib/core/image_quality.dart` (gris, luminosité, netteté, cadrage, conseil) ;
`PoseCamera` mesure la qualité toutes les `every_n_frames` images et l'attache à `PoseFrame.quality` et à l'échantillon
(même sans personne) ; l'écran de séance affiche la cause et l'action. Parité : gris **identique à l'entier près** à OpenCV,
luminosité et netteté à 1e-6 sur une image aléatoire 23×17 avec lignes rembourrées, cadrage identique sur 5 images.
Test d'écran : une image sombre affiche « Trop sombre ».

**Mesuré** : formule de gris identique à `cv2.cvtColor` sur les 16,7 millions de couleurs. Coût en Dart (Mac, mode test JIT,
**pas l'iPhone**) : 4,0 ms en médiane (max 9,4 ms) par image 480×640, une image sur 5, soit ~0,8 ms par image en moyenne.

**Limites.** Seuils `brightness_min = 60` et `sharpness_min = 80` choisis sur image synthétique : **à régler sur l'iPhone**
dans une vraie pièce (la netteté dépend de la résolution et du bruit du capteur). Coût sur l'iPhone : à mesurer.
