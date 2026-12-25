# Fiche — Reconnaître l'exercice : fenêtres, régression logistique, calibration (A6)

> **Prototype synthétique.** Le modèle livré est entraîné sur des personnes **simulées**
> (`lab/train/synthetic.py`). Il sera ré-entraîné par `make train` dès que les volontaires
> seront filmés. Aucun chiffre de cette fiche ne mesure les performances sur de vraies personnes,
> sauf la dernière section (contrôle sur 2 essais réels, sans vérité image par image).

**Intuition.** Un squat, des dips, un squat sauté et le repos ne bougent pas les mêmes
articulations : les genoux plient dans le squat, les coudes plient dans les dips, les chevilles
décollent dans le saut. On résume donc 2 s de mouvement par 10 nombres. Un modèle linéaire, lisible,
apprend quelle combinaison de ces nombres signe chaque exercice.

**Descripteurs d'une fenêtre (2 s, toutes les 0,5 s).** Ce sont : le minimum et l'amplitude du
genou, puis ceux du coude ; l'amplitude de la hanche ; l'inclinaison moyenne du tronc ; le
déplacement vertical des hanches, des épaules et des chevilles (en longueurs de tronc) ; la
distance moyenne entre poignets et épaules. Un signal vu sur moins de la moitié des images est
« absent ». Un descripteur absent est remplacé par la moyenne d'entraînement : il ne pousse vers
aucune classe.

**Formule.** Les descripteurs sont d'abord standardisés : `zᵢ = (xᵢ − μᵢ) / σᵢ`. Chaque classe
`k` reçoit un score `s_k = b_k + Σᵢ w_kᵢ zᵢ`. La probabilité vaut `p_k = exp(s_k / T) / Σⱼ exp(s_j / T)`.
`T` est la **température** : elle est réglée sur les personnes de validation pour que
« 80 % de confiance » veuille dire « juste 8 fois sur 10 ».

**Calibration (ECE).** Les fenêtres sont rangées par confiance en 10 tranches. Dans chaque tranche,
on compare la confiance moyenne au taux de bonnes réponses. L'ECE est l'écart moyen, pondéré par
la taille des tranches.

**Décision tenue.** Le libellé affiché ne change que si la même classe mène avec ≥ 60 % de
confiance pendant 1 s (`recognition.confidence_min`, `recognition.hold_s`). Une fenêtre
ambiguë ne fait donc pas clignoter l'écran.

**Lecture des poids** (`docs/results/classifier.json`). Pour le squat, le poids le plus fort est
négatif sur le déplacement des chevilles (−4,9) : les pieds restent au sol. Pour le saut, les poids
forts sont positifs sur le déplacement des hanches (+2,4) et des épaules (+1,9). Pour le repos, le
poids est très négatif sur le déplacement des épaules (−4,5) : le haut du corps ne bouge presque pas.

## Résultats (prototype, 12 personnes simulées : 8 entraînement, 2 validation, 2 test)
- Fenêtres : 1 489 / 334 / 327 ; régularisation L2 retenue C = 1 ; température T = 0,7.
- Test : exactitude 0,982 ; **F1 macro 0,981** ; ECE 0,029 avant calibration, **0,007** après.
- Confusion (lignes = vérité) : squat 64/65, dips 82/82, saut 52/53, repos 123/127 (3 pris pour
  des dips, 1 pour un saut).
- Figure : `docs/figures/classifier_confusion.png`.
