# Fatigue : la perte de vitesse

**Intuition.** Quand les muscles fatiguent, on monte plus lentement, même si on fait le même mouvement.
Les coachs de force appellent cela la *perte de vitesse* (velocity loss). On compare chaque répétition
à la meilleure de la série.

**Formule.** Pour la répétition n : `v_n = (angle_haut − angle_bas) / durée_de_la_montée` (degrés par seconde),
`v_best` = la plus grande vitesse vue jusque-là, et

`VL_n = 100 · (v_best − v_n) / v_best`

Alerte quand `VL_n ≥ fatigue.vl_alert_pct` (30 dans `config/thresholds.json`).

**Exemple chiffré.** Répétition 1 : le genou monte de 100° à 170° en 0,7 s, donc v = 70 / 0,7 = 100 °/s.
Répétition 4 : de 100° à 170° en 1,0 s, donc v = 70 °/s. Alors VL = 100·(100 − 70)/100 = 30 % : alerte.

**Limites (à dire honnêtement).**
- Le seuil de 30 % vient de la littérature de musculation avec barre ; il n'est pas validé pour le poids du corps.
- La vitesse est dérivée d'un signal bruité (angles en pixels, ~25 images/s) : l'erreur peut atteindre
  quelques pour cent. Elle n'est pas mesurée sur vos vidéos : **à mesurer**.
- Le détecteur conseille de s'arrêter, il ne diagnostique rien (pas un avis médical).
