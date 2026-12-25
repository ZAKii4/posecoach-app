# 21 — Lissage hors ligne sans retard : Rauch-Tung-Striebel (D5)

## Intuition
Un filtre **en direct** (Kalman, One Euro) ne connaît que le passé : quand le genou se met à
remonter, il « croit » encore un peu à la descente, d'où un **retard**. Pour le bilan, la
répétition est finie : on connaît aussi le **futur**. Le lisseur RTS repasse la série à
l'envers et corrige chaque estimation avec ce qui s'est passé ensuite. Le retard disparaît.

## Formules
État x = [angle, vitesse angulaire], vitesse constante perturbée par une accélération blanche
(densité q), mesure de variance r, vrais horodatages :

    F = [[1, dt], [0, 1]]     Q = q·[[dt³/3, dt²/2], [dt²/2, dt]]     H = [1, 0]

1. **Passe avant** = Kalman : prédire (x⁻, P⁻), puis corriger avec la mesure (x⁺, P⁺).
2. **Passe arrière**, de la dernière image à la première :

       C_k   = P⁺_k Fᵀ (P⁻_{k+1})⁻¹
       x_k|N = x⁺_k + C_k (x_{k+1}|N − x⁻_{k+1})

C_k dit « de combien l'erreur de prédiction de demain doit corriger l'estimation
d'aujourd'hui ». Une image cachée est prédite, mais reste « non visible » dans la sortie.

## Exemple chiffré (test unitaire, exécuté)
Rampe de 50 °/s, bruit de 1° : l'erreur quadratique tombe sous 0,6° et l'erreur **moyenne**
reste sous 0,1° (centrée, donc sans retard). Une rampe sans bruit est rendue à 1e-4° près.

## Ce que la mesure a montré (`lab/eval/ablation_rts.py`)
Mêmes séries que D4 (60 séries de rapport, 480/480 répétitions comptées). q = 10 000, r = 1
réglés sur 15 autres séries. Erreur moyenne par rapport au tempo vrai :

| Angle utilisé | Descente | Pause basse | Remontée | Angle le plus bas |
|---|---|---|---|---|
| brut | 40 ms | 70 ms | 33 ms | 2,05° |
| One Euro (app) | 32 ms | **25 ms** | 31 ms | **0,68°** |
| Kalman, passe avant seule | 29 ms | 53 ms | 26 ms | 1,75° |
| **RTS (avant + arrière)** | **19 ms** | 33 ms | **16 ms** | 0,74° |

- La passe arrière fait exactement ce que dit la théorie : par rapport au même Kalman sans
  elle, l'erreur baisse sur tout (descente 29 → 19 ms, angle bas 1,75 → 0,74°).
- Face à One Euro, le gain est **contrasté** : meilleur sur la descente et la remontée
  (−13 et −15 ms), moins bon sur la pause basse (+8 ms), égal sur la profondeur.
- Une image dure 40 ms à 25 images/s : tous ces écarts sont **inférieurs à une demi-image**.

## Décision
RTS **n'est pas porté** dans l'app : le gain est réel mais inférieur à une demi-image et ne
porte pas sur toutes les mesures, alors qu'un nouveau module Dart demanderait sa parité et
son entretien. Le bilan reste sur l'angle One Euro, mesuré au-dessus. RTS reste dans le labo
(`lab/posecoach/rts.py`), prêt si le tournage montre un besoin (tempo jugé à 0,05 s près).
