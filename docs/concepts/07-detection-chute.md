# Fiche — Détecter une chute avec un squelette

**Intuition.** Une chute a une signature : les hanches descendent vite (impact), le corps devient
horizontal (couché), puis la personne ne bouge plus. Alerter tout de suite donnerait trop de fausses
alertes (s'asseoir brusquement) ; on attend donc de confirmer.

**Automate.** NORMAL → IMPACT (vitesse de descente des hanches ≥ `hip_vy_min`, en longueurs de
torse par seconde) → CONFIRMING (tronc presque horizontal et boîte plus large que haute) → ALERT
(immobile `confirm_s` secondes). Debout `recover_s` secondes : CANCELLED.

**Pourquoi des longueurs de torse ?** La vitesse en pixels dépend de la distance à la caméra. Divisée
par la longueur du torse (la plus grande récente), elle ne dépend plus du recul.

**Exemple chiffré.** Torse de 200 px. Les hanches descendent de 300 px en 0,4 s : 750 px/s, soit
3,75 torses/s, au-dessus du seuil 1,2 : IMPACT.

**Ce que nous avons mesuré (URFD, seuils réglés dessus : optimiste).** Sensibilité 28/30, spécificité
33/40. L'alerte à 5 s n'est atteinte dans aucun clip : ils sont trop courts.

**Questions.** Pourquoi le maximum du torse plutôt que sa médiane ? Que faire si le squelette
disparaît pendant la confirmation ? (`tick(t)` : alerte après `confirm_s + lost_skeleton_extra_s`.)
