# 16 — La garde du squelette : inversions gauche/droite et points aberrants (D1)

## Le problème
ML Kit et MediaPipe estiment le squelette **image par image**, sans mémoire. Il en sort deux
pannes classiques :
1. **L'inversion gauche/droite.** Pendant 1 à 5 images, le modèle appelle « genou gauche » le
   genou droit. Sur l'écran, les jambes semblent sauter l'une sur l'autre. Pour la symétrie et
   l'écart des genoux, c'est une erreur grave. Pire : le filtre One Euro **étale** ce saut sur
   plusieurs images.
2. **Le point aberrant.** Un poignet ou une cheville part très loin pendant une image, puis
   revient (vu sur l'essai du 21/12 : poignet, image 342, 85 px aller-retour).

## Intuition
- **Inversion** : entre deux images à 30 images/s, une jambe ne bouge presque pas. On compare
  donc deux hypothèses : « les étiquettes sont bonnes » et « elles sont croisées ». On garde la
  moins chère. C'est un **appariement** (comme le suivi d'objets), réduit à deux possibilités.
- **Point aberrant** : un vrai mouvement rapide reste **régulier**. Un défaut est un **pic**.
  On prédit la position à vitesse constante. Si le point tombe loin de la prédiction **et**
  qu'un de ses os change de longueur, on le déclare non visible. On ne l'invente jamais
  ailleurs (règle du projet : pas de valeur inventée).

## Formules
Inversion, pour une chaîne (jambe : hanche, genou, cheville, talon, pied) :

    garder  = d(G_t, G_{t-1}) + d(D_t, D_{t-1})
    croiser = d(G_t, D_{t-1}) + d(D_t, G_{t-1})

`d` est la distance moyenne des points de la chaîne, en longueurs de tronc. On inverse si
`croiser × swap_ratio < garder` et `garder − croiser > swap_min`. De profil, les deux jambes se
superposent : les deux coûts sont proches et rien n'est changé.

Point aberrant (prédiction à vitesse constante, deux dernières positions acceptées) :

    p̂_t = p_{t1} + (t − t1)/(t1 − t0) · (p_{t1} − p_{t0})
    résidu = |p_t − p̂_t| / tronc
    rejet si résidu > residual_max ET |os_t − médiane(os)| / médiane(os) > bone_tolerance

Le test sur l'os est nécessaire : de face, un bras qui avance raccourcit vraiment à l'image
(raccourcissement perspectif). Sans ce test, un vrai mouvement serait rejeté.

## Exemple chiffré
Tronc 245 px. Le genou était à (400, 700), puis (402, 710) : on prédit (404, 720). Il arrive à
(480, 690). Résidu = √(76² + 30²)/245 = 0,33 > 0,3. La cuisse mesurait 0,85 tronc ; elle en
mesure 0,62, soit 27 % d'écart > 15 %. Le genou est caché pour cette image.

## Ce qu'on a mesuré (`lab/eval/guard_benchmark.py`)
- Simulation **continue** (le générateur du classifieur change la posture des bras en une image
  et aurait faussé la mesure). Corruptions injectées, donc vérité connue. Réglage sur 20 clips,
  rapport sur 60 autres.
- Réglage en grille de `residual_max` × `bone_tolerance` (16 couples), avec la contrainte
  « zéro fausse alerte sur les clips propres ». Le meilleur F1 est à (0,2 ; 0,15), mais il
  rejette 5 points sur l'essai réel, dont 4 sur la cheville éloignée qui bruite d'environ
  30 px : ce n'est pas un défaut. On garde (0,3 ; 0,15) : un seul rejet réel, le vrai pic du
  poignet.
- Rapport : inversions trouvées **100 %** (précision 99,6 %) ; pics trouvés **87,7 %**
  (précision 98,1 %) ; **0 %** de fausses alertes sur les clips propres.
- Erreur de position après One Euro : 0,0261 tronc sans garde → **0,0166** avec garde, contre
  0,0165 pour un squelette **sans défaut**. La garde efface donc presque tout l'effet des défauts.
- Réel : 0 inversion sur 536 images de profil (attendu), 1 point rejeté.
- Figure : `docs/figures/guard_benchmark.png`.

## Limites
- Si l'inversion commence dès la première image, la garde garde la mauvaise étiquette (elle
  n'a rien à comparer). En pratique, la séance commence debout, de face ou de profil.
- Un pic de moins de 15 % de longueur d'os passe ; il est alors petit, et le filtre l'amortit.
