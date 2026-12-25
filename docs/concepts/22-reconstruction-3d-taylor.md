# 22 — Reconstruction 3D monoculaire par raccourcissement (Taylor 2000, D2)

## Le problème : une image perd la profondeur
Une caméra projette le monde 3D sur un plan : un segment qui « fuit » vers la caméra paraît
**plus court**. L'app mesure l'angle du genou **dans l'image**. C'est exact quand la jambe bouge
dans le plan de l'image (vue de profil pure), et faux sinon. Si le téléphone est tourné de θ
par rapport au profil, la composante avant-arrière des segments est écrasée par cos θ : la
cuisse paraît plus verticale, le genou plus ouvert, et le squat **paraît moins profond**.

## L'idée de Taylor
En projection orthographique (à l'échelle près), un os de longueur vraie L dont l'image mesure
l a une différence de profondeur entre ses extrémités de :

    |dz| = √(L² − l²)

- **L** se mesure quand l'os est parallèle à l'image : debout, cuisse et tibia sont verticaux,
  donc dans le plan de l'image quelle que soit la rotation autour de la verticale. Le protocole
  impose déjà 2 s immobile au début : on prend la médiane des longueurs de cette période.
- **Le signe** de dz est l'ambiguïté classique de la méthode (l'os vient-il vers moi ou
  s'éloigne-t-il ?). Pour une jambe qui bouge dans son plan sagittal, la profondeur de chaque os
  vaut −tan θ · u (u : sa composante horizontale dans l'image) : elle a le signe de u, au même
  facteur près pour les deux os, et un angle ne dépend pas de ce signe commun.
- On reconstruit les deux vecteurs (u, v, dz) et on calcule l'angle en 3D.

## Exemple chiffré (test unitaire, exécuté)
Jambe en squat profond, caméra tournée de 45° : l'angle de l'image dépasse le vrai de plus de
10° ; Taylor redonne l'angle vrai à 1e-6° près à 0°, 20°, 40° et 60°.

## Ce que la mesure a montré (`lab/eval/monocular_3d.py`)
40 personnes simulées en 3D (1,5 s debout, puis 4 squats), bruit de 1 à 3 px par point,
projection orthographique **et** perspective depuis 2,5 m (vrai téléphone). Rien n'est réglé :
les longueurs viennent de chaque clip.

| Rotation | Erreur moyenne 2D / Taylor (persp.) | Point bas, biais 2D | Répétitions mal jugées 2D / Taylor (persp.) |
|---|---|---|---|
| 0° | 1,08° / 2,25° | −1,1° | 3,8 % / 3,8 % |
| 15° | 1,83° / 2,28° | +1,4° | 3,1 % / 3,1 % |
| 20° | 2,62° / 2,32° | +2,8° | 8,8 % / 3,8 % |
| 30° | 5,04° / 2,37° | +6,8° | 23,1 % / 2,5 % |
| 45° | 10,69° / 2,49° | +16,0° | 45,6 % / 3,8 % |
| 60° | 19,04° / 2,67° | +30,5° | 79,4 % / 4,4 % |

- L'angle 2D se dégrade vite à partir de **20°** : à 30°, presque une répétition sur quatre
  est jugée à tort « pas assez bas » (le biais est toujours dans ce sens).
- Taylor reste vers **2,3-2,7°** d'erreur jusqu'à 60°, même en perspective (hors de son
  hypothèse), et garde ~3-4 % de décisions erronées.
- Près du profil (< 20°), l'angle 2D est **meilleur** : Taylor ajoute le bruit des longueurs
  (une image plus longue que L par le bruit donne dz = 0, une plus courte invente un peu de
  profondeur).

## Décision
- L'app reste en 2D : le protocole et le détecteur de vue placent le téléphone de profil, zone
  où l'angle 2D est le meilleur.
- **Règle de placement chiffrée** : rester à moins de ~15° du profil (au-delà de 20°, les
  erreurs de profondeur triplent).
- Perspective : brancher Taylor si un jour l'app estime la rotation (au-delà de 20°).

## Limites
Jambe dans un plan (pas de genoux qui s'écartent) ; corps simulé ; calibrage sur une station
debout réellement immobile.
