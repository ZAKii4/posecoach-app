# 18 — Répétition atypique par la distance de Mahalanobis (D6, R1)

## Intuition
Chaque répétition est résumée par 3 nombres : amplitude (°), durée de descente et de remontée
(s). « Atypique » veut dire « loin de **tes** répétitions de cette séance ». La distance
euclidienne mélangerait des degrés et des secondes et ignorerait que certaines mesures varient
naturellement plus que d'autres. Mahalanobis mesure l'écart **en nombre d'écarts-types**, et
tient compte des corrélations (une descente plus longue va souvent avec plus d'amplitude).

## Formule
Sur les répétitions propres déjà vues (au moins `anomaly.min_reference` = 3) : moyenne μ et
covariance Σ. On ajoute un plancher physique sur la diagonale (`floor_range_deg`² = 25 °²,
`floor_time_s`² = 0,01 s²), sinon une personne très régulière aurait Σ presque singulière et
chaque petite variation déclencherait une alerte.

    d_M(x) = √( (x − μ)ᵀ (Σ + diag(plancher))⁻¹ (x − μ) )      atypique si d_M ≥ 3

Le « moteur » affiché est la mesure au plus grand |x_j − μ_j| / √Σ_jj. Une répétition atypique
n'entre pas dans la référence (elle ne la contamine pas).

## Exemple chiffré (essai réel du 21/12, exécuté)
Répétitions 1 à 3 : amplitudes 114,7 / 118,1 / 117,2°, descentes 0,48 / 0,44 / 0,44 s.
Répétition 4 : d_M = 0,83 ; répétition 5 : d_M = 0,58. Rien d'atypique, comme attendu sur une
série régulière.

## Simulation (exécutée, paramètres choisis par nous)
1 000 séances de 10 répétitions (amplitude 115 ± 3°, descente 0,45 ± 0,03 s, remontée
0,62 ± 0,04 s), une répétition modifiée :
- amplitude −30° : **1 000 / 1 000** trouvées ; remontée × 1,8 : **992 / 1 000** ;
- descente divisée par 2 (0,45 → 0,22 s) : **2 / 1 000** seulement ;
- fausses alertes : **0 / 18 000** répétitions normales.

## Limites
Le plancher de 0,10 s rend le détecteur aveugle à un écart de durée de l'ordre de 0,2 s : une
descente déjà rapide qui devient deux fois plus rapide n'est pas signalée. C'est le prix du zéro
fausse alerte ; la vitesse de descente reste jugée par le coach tempo (fiche 9 et R3). Le
plancher sera revu sur le jeu maison.
