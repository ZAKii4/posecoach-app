# Fiche — Filtre One Euro et ablation des filtres (A1)

**Intuition.** Un filtre passe-bas fort supprime le tremblement mais crée du retard ; un filtre
faible suit le mouvement mais tremble. Le filtre One Euro (Casiez, Roussel et Vogel, CHI 2012)
change de réglage à chaque image : **au repos il lisse fort, en mouvement rapide il lisse peu**.
La vitesse décide.

**Formule (une coordonnée, pas de temps dt).**
- facteur d'un passe-bas de coupure fc : `α(fc) = 1 / (1 + 1 / (2π · fc · dt))` ;
- vitesse lissée : `ṡ ← ṡ + α(d_cutoff) · ((x − x̂) / dt − ṡ)` ;
- coupure adaptée : `fc = w · (min_cutoff + beta · |ṡ|)`, avec `w = max(v, plancher)²` (un point
  peu visible déplace moins l'estimation, comme le R(v) du Kalman) ;
- sortie : `x̂ ← x̂ + α(fc) · (x − x̂)`.

**Exemple chiffré** (réglage retenu : `min_cutoff` 0,3 Hz, `beta` 30, 25 images/s, dt = 0,04 s).
- Au repos (ṡ ≈ 0) : fc = 0,3 Hz, α = 0,070. Estimation 0,500, mesure bruitée 0,510 :
  nouvelle estimation 0,5007. Le bruit passe à 7 %.
- Hanche qui descend à 0,5 unité/s : fc = 0,3 + 30 × 0,5 = 15,3 Hz, α = 0,794. La sortie suit
  presque la mesure : peu de retard.

## Ablation (`lab/eval/ablation_filters.py`, figure `docs/figures/ablation_filters.png`)

Protocole : un squelette synthétique de profil dont l'angle du genou est **connu** (3 s de repos,
4 squats de 2 s, 4 squats rapides de 1 s), bruit blanc de 0,0035 en coordonnées normalisées
(mesuré sur l'essai réel immobile du 19/12 : 0,003 à 0,004). Chaque filtre a **sa propre grille**
(moyenne : fenêtre ; Kalman : q ; One Euro : fc et beta) et les **mêmes critères**, réglés sur les
tirages 0 à 4 et rapportés sur 20 autres tirages. Puis les deux CSV réels, sans vérité.

Critère retenu (celui de Casiez) : **plus petit tremblement au repos avec un retard en mouvement
rapide ≤ 20 ms** (une demi-image). Retard mesuré sous l'image par interpolation parabolique.

| Filtre (réglage retenu) | Tremblement repos | Retard rapide | RMSE | Biais du point bas | Comptage | Réel immobile 19/12 |
|---|---|---|---|---|---|---|
| brut | 1,59° | 0 ms | 1,64° | −0,94° | 8/8 | 0,85° |
| moyenne mobile (la meilleure fenêtre est 1 = brut) | 1,59° | 0 ms | 1,64° | −0,94° | 8/8 | 0,85° |
| Kalman (q = 0,03) | 1,08° | 11 ms | 2,08° | −2,49° | 8/8 | 0,64° |
| **One Euro** (0,3 ; 30) | **0,60°** | 17 ms | 2,56° | **+0,21°** | 8/8 | **0,43°** |

Avec le critère « plus petite RMSE », One Euro (2,5 ; 300) donne 1,41° contre 1,44° pour Kalman
et 1,64° en brut, pour 1,21° de tremblement et 3 ms de retard. La moyenne mobile n'améliore
jamais : une fenêtre de 2 retarde déjà d'une demi-image.

Sur l'essai réel du 21/12 (5 squats) : 5 comptés avec chaque filtre. Le « repos » des 1,2
premières secondes y contient un léger mouvement : le tremblement y baisse peu (3,17° → 2,85°).

**Lecture honnête.** One Euro **ne domine pas strictement** : au réglage retenu, sa RMSE en
mouvement dépasse celle du brut, à cause de 17 ms de retard. Il est activé (`stabilizer.method`)
parce que les critères utiles à l'app vont dans son sens : tremblement à l'écran divisé par deux,
point bas sans biais (la profondeur est jugée là), comptage inchangé, retard inférieur à une
demi-image.

**Le saut n'est pas lissé** (`stabilizer.exercises` : squat, dips). La hauteur vient du temps de
vol ; un filtre causal déplace les instants de décollage et d'atterrissage. Mesuré : sur 60 sauts
simulés à 25 images/s, 51 mesurés en brut (biais +0,8 cm) contre 36 avec le filtre (+1,2 cm) ; sur
la démonstration de l'app (vérité 0,196 m), 0,194 m en brut, 0,242 m avec le filtre.

La surveillance de chute reste sur le squelette brut : ses seuils ont été réglés et évalués sans
filtre, et un lissage réduit le pic de vitesse de la hanche.

Fichiers : `lab/posecoach/stabilizer.py`, `app/lib/core/stabilizer.dart` (parité 1e-6 pour les
quatre méthodes), `lab/eval/ablation_filters.py`, `docs/figures/ablation_filters.png`.

**Questions.** Pourquoi `beta` règle-t-il le retard et `min_cutoff` le tremblement ? Pourquoi un
filtre causal ne peut-il pas être à la fois sans retard et sans bruit ?
