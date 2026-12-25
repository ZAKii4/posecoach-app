# Fiche — Lissage de Kalman et bruit lié à la visibilité

**Intuition.** Le modèle donne une position bruitée à chaque image. Un filtre de Kalman garde une
estimation (position et vitesse) et la corrige un peu à chaque mesure : beaucoup si la mesure est
fiable, peu si elle est douteuse. Le réglage « fiable ou douteux » est la variance R de la mesure.

**Formule (une coordonnée, vitesse constante).** Prédire : `x ← F x`, `P ← F P Fᵀ + Q`, avec
`F = [[1, dt], [0, 1]]`. Corriger : `K = P[:,0] / (P[0,0] + R)`, `x ← x + K (mesure − x[0])`.
Ici `R = r0 / max(v, plancher)²` : une visibilité de 0,5 multiplie la variance par 4 par rapport à 1.

**Exemple chiffré.** Estimation 0,500, `P00 = 0,01`, `r0 = 0,005`. Mesure 0,600.
Avec `v = 1` : `K = 0,01 / (0,01 + 0,005) = 0,67`, nouvelle estimation 0,567.
Avec `v = 0,5` : `R = 0,02`, `K = 0,01 / 0,03 = 0,33`, nouvelle estimation 0,533 : on fait moins
confiance à la mesure douteuse.

**Ce que nous avons mesuré.** Sur un essai réel, le lissage baisse le bruit au repos de 3,17° à
2,45° mais retarde les répétitions d'environ 200 ms. Il n'est donc pas dans la chaîne de comptage.
Fichiers : `lab/posecoach/stabilizer.py`, `app/lib/core/stabilizer.dart`, `lab/eval/ablation_stabilizer.py`.

**Questions.** Pourquoi un `q` plus grand réduit-il le retard ? Que perd-on en l'augmentant ?
