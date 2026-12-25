# Fiche — Comparer deux extracteurs de squelette : synchronisation et Bland-Altman (A3)

**Intuition.** L'app utilise ML Kit sur l'iPhone. Le labo utilise MediaPipe sur les vidéos. Pour
savoir si les seuils réglés au labo valent sur l'iPhone, on filme la même série avec les deux et on
compare les angles. Mais les deux enregistrements ne démarrent pas au même instant : il faut d'abord
les **recaler**.

**Synchronisation par corrélation croisée.** On rééchantillonne les deux courbes d'angle du genou
sur une grille commune (30 Hz). Pour chaque décalage `k` entre −5 s et +5 s, on calcule la
corrélation de Pearson `r(k)` sur les points communs. Le bon décalage est celui qui maximise
`r(k)`. On l'affine sous le pas de la grille avec une parabole passant par `r(k−1)`, `r(k)`,
`r(k+1)` : `δ = ½ (r₋ − r₊) / (r₋ − 2r + r₊)`.

**Bland-Altman.** Pour chaque instant, `d = angle_MediaPipe − angle_MLKit`.
- **Biais** = moyenne de `d` : un extracteur voit-il systématiquement le genou plus fléchi ?
- **Limites d'accord à 95 %** = biais ± 1,96 × écart-type de `d` : 95 % des écarts tombent dedans.

On trace `d` en fonction de la moyenne des deux : si les écarts grandissent en flexion profonde, on
le voit. On rapporte aussi l'erreur absolue moyenne (MAE) et la racine de l'erreur quadratique
moyenne (RMSE).

**Exemple chiffré** (test `test_known_shift_and_noise_are_recovered`). On décale une série de
1,37 s, on ajoute un biais de 3° et un bruit de 2° sur chaque série. Le script retrouve le décalage
à moins d'un demi-pas (17 ms) et un biais de 3 ± 0,5°. La demi-largeur des limites vaut
1,96 × 2 × √2 ≈ 5,5° (deux bruits indépendants s'additionnent en variance).

**Contrôle sur données réelles (pas un résultat).** On a comparé l'essai du 21/12 à une copie
décalée de 0,962 s et bruitée de 0,003 (coordonnées normalisées). Le décalage retrouvé est de
0,962 s ; la MAE va de 0,3 à 2,7° selon l'angle et le biais est inférieur à 0,1°.

**Mesure réelle ML Kit vs MediaPipe : à mesurer** (procédure dans `lab/eval/compare_extractors.py`,
Phase 3, point 3 bis).
