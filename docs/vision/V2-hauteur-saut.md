# V2 — Hauteur de saut

## Brainstorming
**Problème.** Le jump squat est compté par son vol, mais on ne dit pas « de combien » on a sauté. La hauteur est le résultat
que veut voir un sportif.

**Concept (balistique).** Pendant le vol, le corps n'est soumis qu'à la gravité : la hauteur est une parabole. Si le vol
dure `T`, il monte pendant `T/2` et `h = ½·g·(T/2)² = g·T²/8`. Avantage : **aucune échelle en pixels** n'est nécessaire,
seulement le temps.

**Exemple chiffré.** Vol de 0,5 s : `h = 9,81 × 0,25 / 8 = 0,306 m`. Vol de 0,4 s : 0,196 m.

**Difficulté.** On ne voit le vol qu'à partir du moment où la cheville a monté d'un seuil `d` (en longueurs de tronc) : le
temps mesuré `T_m` est trop court. Pour une parabole, la partie au-dessus de `d` a pour durée
`T_m = sqrt(T² − 8d/g)`, donc `H = g·T_m²/8 + d`. La correction demande `d` en mètres, donc une hypothèse sur la longueur
du tronc (`jump_height.torso_m`, 0,5 m par défaut : **à mesurer sur chaque personne**). Son effet est petit (d ≈ 4 cm).

| Option | Pour | Contre |
|---|---|---|
| A. Temps de vol + correction du seuil (choisie) | pas d'échelle pour le terme principal ; formule vérifiable | précision limitée par 25 images/s (40 ms) |
| B. Montée maximale de la cheville × taille du tronc | intuitif | dépend entièrement de la longueur du tronc et du bruit de pose |
| C. Double intégration d'accélération | — | pas d'accéléromètre utilisé, dérive : écartée |

**Choix : A**, avec interpolation linéaire du franchissement du seuil entre deux images (gain ~½ image).

## Plan
- Config : `jump_height: {torso_m, ground_percentile}`.
- `lab/posecoach/jump_height.py` : `jump_height(event, config)` → `JumpResult(flight_s, height_m)` ou None.
  Sol = percentile `ground_percentile` de la hauteur de cheville de la répétition ; vol = plus longue suite d'images où la
  cheville est au-dessus du sol de plus de `flight_rise × ground_ratio` ; franchissements interpolés.
- Tests d'abord : parabole synthétique de 0,5 s à 1 kHz (erreur < 2 mm) puis à 25 images/s (erreur < 2 cm), pas de vol → None,
  cheville invisible → None.
- Port Dart `app/lib/coaching/jump_height.dart`, branché dans `SessionRep`, affiché au bilan.
- Critère de fin : tests verts, parité, et **aucune validation sur de vrais sauts** (jamais filmés) : à mesurer.

## Réalisation / Résultat
**Fait** : `lab/posecoach/jump_height.py`, `app/lib/coaching/jump_height.dart` (parité à 1e-6 sur le scénario `jump_squat`),
clé `jump_height` dans la config, hauteur affichée après chaque saut et « meilleur saut » au bilan. 6 tests Python.

**Mesuré sur parabole synthétique sans bruit** (vol de 0,4 / 0,5 / 0,6 s) : à 1 kHz l'erreur est < 1 mm ; à 25 images/s elle
est d'au plus 4 mm (0,310 m trouvé pour 0,3065 m attendu à 0,5 s). **Ce n'est pas une mesure réelle** : le bruit de pose
n'est pas simulé.

**Limites.** Aucun saut réel n'a été filmé : l'erreur sur de vrais sauts est **à mesurer** (par exemple contre un saut
chronométré ou une application de référence). Le sol est estimé par un percentile : si le vol dure plus de 25 % de la
répétition, il est faux. La longueur du tronc (0,5 m) n'influence que le terme de correction (~4 cm).
