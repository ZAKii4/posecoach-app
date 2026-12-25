# 20 — Vitesse de remontée : différences finies, Savitzky-Golay et découpage de la phase (D4)

## Le problème
La fatigue (fiche 9) se mesure par la **perte de vitesse** : VL = 100 × (v_meilleure − v) / v_meilleure.
Sur un essai réel du 21/12, la perte maximale valait 10,9 % sur le brut et 18,3 % avec le lissage
One Euro. Quand deux mesures du même geste diffèrent de 7 points, au moins l'une est fausse.
Il fallait savoir laquelle, sur des données dont on **connaît** la vérité.

## Savitzky-Golay (1964)
**Intuition.** Pour dériver un signal bruité, on n'utilise pas deux points (le bruit est
divisé par un tout petit dt, donc amplifié). On ajuste localement une parabole aux `w` points
voisins par moindres carrés. Sa valeur donne le signal lissé, sa pente donne la dérivée. Comme
la fenêtre est centrée, il n'y a **aucun retard** (contrairement à un filtre causal) ; c'est
possible ici parce que la répétition est déjà terminée quand on la mesure.

**Formule.** Autour de l'échantillon i, avec d = t_j − t_i :

    min_{a,b,c} Σ_j (a + b d_j + c d_j² − θ_j)²      θ̂_i = a,   θ̇_i = b

On résout le système normal 3 × 3 (Σ d^(r+c)) · [a b c] = Σ d^r θ. On le fait sur les **vrais
horodatages** de l'iPhone (irréguliers) : c'est exact pour toute parabole (test unitaire). Sur une
grille régulière, c'est exactement le filtre de Savitzky-Golay.

**Exemple chiffré (exécuté).** Bruit blanc d'écart-type 1, fenêtre de 11 points : l'écart-type
après lissage vaut environ 0,45 (théorie : √0,207 = 0,455).

## Ce que la mesure a montré (`lab/eval/ablation_velocity.py`)
Simulation : squelette de profil bruité comme sur l'iPhone, 8 squats par série dont la vitesse
vraie baisse de 35 %, une pause de 0,1 à 0,25 s en bas, horodatages à ± 4 ms. Réglage de la
fenêtre sur 15 séries, rapport sur 60 autres (480/480 répétitions comptées).

| Estimateur de la vitesse | Erreur moyenne sur VL (points) | 90ᵉ centile |
|---|---|---|
| point bas → point haut, brut (ancienne méthode) | 7,71 | 16,10 |
| point bas → point haut, One Euro (app avant D4) | 6,86 | 15,00 |
| point bas → point haut, Savitzky-Golay (w = 19) | 3,31 | 7,36 |
| pic de la dérivée Savitzky-Golay (w = 23) | 3,72 | 8,55 |
| **bande de 5°, One Euro (retenu)** | **2,43** | **5,47** |
| bande de 5°, Savitzky-Golay (w = 19) | 2,80 | 5,72 |

**Le vrai défaut n'était pas le bruit, mais la définition.** « Du point le plus bas au plus
haut » fait partir la remontée n'importe où dans la **pause du bas** : le point le plus bas d'un
plateau bruité tombe au hasard. Découper la remontée entre la sortie de la bande de 5° du bas et
l'entrée dans la bande de 5° du haut (la même bande que le tempo) divise l'erreur par 2,8.
Ensuite, Savitzky-Golay n'apporte plus rien sur One Euro (2,80 contre 2,43), et sa fenêtre est
instable : l'erreur du pic passe de 2,79 au réglage à 3,72 au rapport.

## Décision
- La fatigue (Python et Dart, parité testée) mesure la remontée **dans les bandes**, sur
  l'angle One Euro déjà calculé par l'app.
- Pour la **fatigue**, Savitzky-Golay reste un outil du labo (`lab/posecoach/savgol.py`) : pas de gain
  mesuré. Il est porté dans l'app depuis E4 (`app/lib/core/savgol.dart`), seulement pour dessiner la
  vitesse dans la revue.
- Ton essai du 21/12 : vitesses 180,5 / 194,6 / 185,1 / 203,7 / 175,5 °/s ; perte maximale
  **13,8 %** (répétition 5), contre 18,3 % avec l'ancienne définition.

## Limites
Vérité simulée : l'écart entre la forme réelle d'une remontée et la demi-cosinus simulée n'est
pas mesuré. À confirmer sur une série jusqu'à l'échec au tournage.
