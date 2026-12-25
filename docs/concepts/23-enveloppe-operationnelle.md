# 23 — Enveloppe opérationnelle : jusqu'où la chaîne tient

## Intuition
Un avion a une enveloppe de vol : dans certaines limites de vitesse et d'altitude, il répond ; au-delà,
il décroche. Une chaîne de vision aussi. La question utile n'est pas « marche-t-elle ? », mais
« **à partir de quand** cesse-t-elle de marcher ? ». On dégrade une chose à la fois et on regarde où la
courbe se casse.

## Méthode
Un mouvement **continu** à vérité connue (angle du genou, inclinaison du buste, vol balistique) est filmé
par une caméra simulée. Toute la chaîne de l'app tourne ensuite : garde, One Euro, angles, compteur, règles
de posture, tempo, hauteur de saut. Trois mouvements : squat normal (environ 2,8 s), squat rapide (environ
1,1 s), jump squat. 40 séries par point. Une série de squats mélange 4 répétitions correctes, 2 avec le
buste trop penché et 2 pas assez basses, qui **ne doivent pas** être comptées.

    erreur de comptage = |compté − vrai| / vrai          cible du cahier : < 10 %
    bien jugée = trouvée une fois, comptée comme il faut, avec exactement les bonnes fautes

## Exemple chiffré
Le compteur prend la médiane de 3 images. À 7,5 img/s, 3 images durent 3 / 7,5 = **0,40 s** : juste la durée
de la répétition la plus courte acceptée (`min_rep_s` = 0,4 s). À 6 img/s, elles durent 0,50 s : le bas d'un
squat rapide disparaît dans la médiane. La théorie prévoit donc une cassure entre 7,5 et 6.

## Résultat mesuré (`lab/eval/operating_envelope.py`, environ 45 s)

![Enveloppe opérationnelle](../figures/operating_envelope.png)

**Cadence** (erreur de comptage / répétitions bien jugées) :

| Images/s | Squat normal | Squat rapide | Jump squat | Erreur de hauteur de saut |
|---|---|---|---|---|
| 25 (iPhone mesuré) | 0 % / 100 % | 0 % / 100 % | 0 % / 100 % | 0,4 cm |
| 15 | 0 % / 100 % | 0 % / 100 % | 0 % / 100 % | 0,9 cm |
| 12 | 0 % / 100 % | 0 % / 100 % | 0 % / 100 % | 1,5 cm |
| **9** (posture coupée en dessous) | 0 % / 100 % | 0 % / 100 % | 0 % / **87,9 %** | 2,9 cm |
| **7,5** (comptage signalé en dessous) | 0 % / 100 % | **2,1 %** / 98,4 % | 0 % / 65,4 % | 3,9 cm |
| 6 | 0 % / 100 % | **25,4 %** / 78,1 % | 0 % / 28,7 % | 6,5 cm |
| 4 | 0 % / 100 % | 90,4 % / 20,6 % | 19,2 % / 0 % | 11,6 cm |

- **7,5 img/s est confirmé** pour le comptage : la cassure est là où le calcul la prévoit.
- **9 img/s est confirmé pour le squat**, même rapide. Il est **un peu permissif pour le jump squat** : une
  réception bien amortie tient alors en deux ou trois images. Le seuil n'est pas changé ici : ces données
  sont simulées, et l'iPhone mesuré tourne à 25 img/s.

**Images perdues.** Perdues **au hasard**, 40 % ne changent presque rien (au plus 1,3 % d'erreur). Perdues
**par salves** de 0,2 à 0,6 s, l'erreur passe la cible entre 10 et 15 % de pertes pour le squat rapide et le
saut, et au-delà de 30 % pour le squat normal. Ce n'est donc pas la quantité d'images perdues qui compte,
mais la **durée des trous** : un meuble devant la jambe est bien pire qu'un détecteur qui hésite.

**Bruit.** Jusqu'à σ = 0,025 (12 px sur 480, sept fois le bruit nominal de 0,0035), l'erreur de comptage
reste nulle et au moins 95 % des répétitions sont bien jugées. La mesure fine souffre avant : l'erreur sur
l'angle le plus bas du squat passe de 0,5° à 8,0°.

## Le bug que cette étude a trouvé
Au premier passage, le jump squat ratait 5 % des sauts au réglage nominal et 45 % à σ = 0,0075. La hauteur
des chevilles est divisée par le plus long tronc vu, et ce maximum grandit au fil des images. S'il grandit
de quelques pour cent pendant un vol, le sol semble avoir bougé : le compteur restait « en l'air »
**jusqu'à la fin de la séance**. Un pas en arrière entre deux sauts produisait le même blocage.
Correction, en Python et en Dart : les hauteurs sont comparées à la même échelle (`torso_px`), et un « vol »
de plus de 1 s, impossible, fait reprendre le sol (`jump_squat.max_flight_s`). Après correction : 0 %
partout dans la plage de bruit. Les tests échouent sans elle.

## Limites
- Personnes **simulées**, vue de profil parfaite, une seule dégradation à la fois ; pas de dips.
- Fautes franches (buste à 55-62° pour un seuil de 45°) : près du seuil, le bruit pèserait davantage.
- Bruit blanc : les vraies erreurs de ML Kit sont corrélées dans le temps et peuvent dériver.
- L'enveloppe dit où la chaîne casse sûrement, pas qu'elle réussit partout avant. Sur de vraies personnes :
  [À MESURER AU TOURNAGE — commande : make shoot-report].
