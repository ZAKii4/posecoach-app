# M5 — Compter les répétitions

**Intuition.** On suit un seul angle (genou au squat, coude aux dips). Une répétition est un
aller-retour haut → bas → haut. Deux seuils différents (hystérésis) évitent qu'un angle qui
tremble autour d'une limite soit compté plusieurs fois.

**Formules.** Angle en B : `θ = arccos( (BA·BC) / (|BA|·|BC|) )`, calculé en pixels.
Filtre : `θ̃(t) = médiane(θ(t), θ(t−1), θ(t−2))`.
Squat : U = 160°, D = 100°, marge h = 10°. Départ si `θ̃ < U−h`, bas si `θ̃ ≤ D`,
fin si `θ̃ ≥ U`.

**Exemple.** Angles 175, 140, **175 (aberrant)**, 110, 90 : la médiane de (140, 175, 110)
vaut 140, l'image aberrante disparaît. Sur 175 → 130 → 99 → 101 → 99 → 165, le tremblement
autour de 100° compte 1 répétition, car on ne quitte l'état « bas » qu'au-dessus de 110°.

**Mesure (synthétique, pas encore de données réelles).** 200 tirages de 10 squats, bruit de
3°, 3 % d'images aberrantes : sans médiane 11,40 comptés (et 3,92 sur des squats trop hauts),
avec médiane 10,03 (et 0,10). Commande : `PYTHONPATH=lab uv run python lab/eval/sim_counting.py`.

**Pièges.**
- La médiane ajoute une image de retard (33 ms à 30 images/s).
- Deux images aberrantes de suite passent encore.
- De face, la flexion du genou se voit mal en 2D : filmer de profil.

**Question.** *Pourquoi une médiane et pas une moyenne ?*
La moyenne de (140, 175, 110) donne 141,7 ici, mais de (175, 175, 40) elle donne 130 : une
seule valeur fausse la tire. La médiane donne 175 : elle ignore une valeur isolée, quelle que
soit son amplitude.
