# Fiche — Évaluer honnêtement : intervalles, personnes, test gelé

**Séparer par personne.** Les séries d'une même personne se ressemblent : mélanger ses séries entre
entraînement et test fait croire que le modèle généralise. On sépare donc par personne, et on
gèle le jeu de test (empreinte dans `data/splits.json`) avant de regarder quoi que ce soit.

**Intervalle de Wilson.** Pour 28 réussites sur 30, la proportion est 93,3 %, mais l'intervalle à
95 % est [78,7 ; 98,2] : avec peu d'exemples, on ne peut pas affirmer plus. Formule :
`(p + z²/2n ± z·√(p(1−p)/n + z²/4n²)) / (1 + z²/n)`, `z = 1,96`.

**Bootstrap par personne.** On tire des personnes (pas des séries) avec remise et on recalcule la
métrique : l'intervalle reflète l'écart entre personnes. Sans deux personnes, pas d'intervalle.

**Métriques de comptage.** MAE normalisée = moyenne de `|compté − annoncé| / annoncé` (cible < 0,10).
OBO = part des séries à une répétition près (cible > 80 %). Exemple : (7, 8), (10, 10), (7, 5)
donnent `(0,125 + 0 + 0,4) / 3 = 0,175`.

**Accord entre annotateurs.** Kappa de Cohen (cible ≥ 0,6) pour les erreurs, ICC pour les notes
(vérifié sur l'exemple publié de Shrout et Fleiss : 0,29 et 0,71).

**Référence circulaire.** Juger la posture sur le squelette du modèle, c'est le noter avec lui-même.
On utilise la faute demandée au volontaire (`scripted_fault`).

Fichiers : `lab/eval/metrics.py`, `eval_counting.py`, `eval_posture.py`, `agreement.py`, `data/splits.py`.
