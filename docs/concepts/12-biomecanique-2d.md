# Fiche — Biomécanique 2D : centre de masse, équilibre, symétrie, score composite (A5)

**Intuition.** Le corps est une chaîne de segments (tête, tronc, bras, avant-bras, mains, cuisses,
jambes, pieds). Chaque segment a une masse connue en fraction du corps et un centre de masse à
une position connue le long du segment (tables anthropométriques de Winter). Le centre de masse du
corps est la moyenne des centres des segments, pondérée par leurs masses. S'il sort de la zone
des pieds, la personne doit faire un pas ou tomber.

**Formule.** `CoM = Σ mᵢ · (Pᵢ + rᵢ · (Dᵢ − Pᵢ))`, avec `Pᵢ` et `Dᵢ` les extrémités proximale et
distale du segment `i` en pixels, `mᵢ` sa fraction de masse et `rᵢ` la position de son centre
(`biomech.segments` : tête 0,081 à l'oreille ; tronc 0,497 à 0,50 ; bras 0,028 à 0,436 ;
avant-bras 0,016 à 0,430 ; main 0,006 à 0,506 ; cuisse 0,100 à 0,433 ; jambe 0,0465 à 0,433 ;
pied 0,0145 à 0,50 ; total 1). Équilibre : `(CoM_x − milieu des pieds) / (demi-largeur des pieds)`,
où les pieds sont les talons et les pointes : 0 au milieu, ±1 au bord, au-delà = hors appui.
Symétrie (de face) : `|genou_g − genou_d|`, bascule du bassin et des épaules =
`atan2(y_droit − y_gauche, |x_droit − x_gauche|)`.

**Exemple chiffré** (test `test_moving_one_segment_moves_the_centre_by_its_mass_fraction`) : la
tête pèse 8,1 % du corps ; la déplacer de 40 px déplace le centre de masse de 0,081 × 40 = 3,24 px.

**Règle « invisible = None ».** Un seul point d'extrémité caché donne `None` : aucun segment n'est
recopié de l'autre côté. Sur l'essai réel du 21/12, le centre de masse existe sur 325 images sur 353.

**Score composite (0-100), transparent.**
| Sous-score | Calcul | Poids (`score.weights`) |
|---|---|---|
| Amplitude | angle le plus bas entre `angle_up` (0) et `angle_down` (100), linéaire | 0,30 |
| Posture | 100 × max(0, 1 − 0,5 × nombre d'erreurs) | 0,30 |
| Contrôle | durée de descente / 1,0 s, plafonnée à 100 (repère, pas une norme) | 0,15 |
| Régularité | note DTW de V3 | 0,15 |
| Symétrie | de face seulement : 100 × max(0, 1 − écart des genoux / 20°) | 0,10 |
Un sous-score absent est **retiré** et les poids restants sont renormalisés : jamais compté comme 0.
