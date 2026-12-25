# F9 — Tests de performance : assis-debout 30 s et mobilité

Lot 3 de l'étude de l'existant. My Jump Lab propose plus de
30 tests et Kemtai mesure l'amplitude articulaire ; PoseCoach ajoute deux tests mesurables avec le squelette
seul.

## Brainstorming

| Test | Pour | Contre | Choix |
|---|---|---|---|
| **Assis-debout 30 s** (CDC STEADI) | protocole public, repères par âge publiés | demande une chaise | **fait** |
| **Mobilité en squat profond** | réutilise le squat ; l'inclinaison du tibia est un indicateur connu de la souplesse de cheville | pas de norme vérifiée pour une mesure au téléphone | **fait**, sans norme |
| Sauts répétés, indice de réactivité (vol / contact) | classique en préparation physique | il faut des rebonds rapides, genoux peu fléchis ; notre compteur de jump squat exige une descente sous 110° | **non fait** : il faudrait un compteur de rebonds dédié |

## Concepts

**Assis-debout.** Protocole CDC STEADI : assis au milieu de la chaise, bras croisés sur la poitrine, se lever
complètement et se rasseoir le plus de fois possible en 30 s ; un lever à plus de mi-hauteur à la fin compte ;
si les bras servent, le score est 0. Sur le squelette :
- un lever compte quand l'angle du genou filtré (médiane de 3) atteint `standing_min` (160°) après être passé
  sous `seated_max` (110°) ; commencer debout ne compte pas ;
- à la fin : un lever en cours au-delà de (110 + 160) / 2 = 135° compte ;
- **bras** : distance moyenne des poignets au centre des épaules, en longueurs de tronc (nouvelle mesure
  `wrist_shoulder`) ; au-delà de `arms_max` (0,6, filtrée), le test est signalé nul (le nombre est gardé).
- Repères affichés (CDC STEADI, « sous la moyenne si moins de ») : 60-64 ans : hommes 14, femmes 12 ;
  65-69 : 12 / 11 ; 70-74 : 12 / 10 ; 75-79 : 11 / 10 ; 80-84 : 10 / 9 ; 85-89 : 8 / 8 ; 90-94 : 7 / 4.
  L'app ne demande ni l'âge ni le sexe : le tableau est affiché tel quel.

**Mobilité.** Trois squats profonds lents ; à l'image du plus petit angle du genou : le genou, l'**inclinaison du
tibia** par rapport à la verticale (nouveaux angles `shin_l` / `shin_r`, comme le test genou-mur) et le buste.

**Exemple chiffré** (test `test_nothing_is_counted_after_30_seconds`) : levers de 2 s après 1 s assis ; le
lever n°k est vu à 2 + 2k s (la médiane de 3 le voit une image plus tard) ; k = 0 à 14 tiennent dans les 30 s :
**15 levers**.

## Réalisation

- `lab/posecoach/chair_stand.py`, `lab/posecoach/mobility.py` et leurs miroirs Dart ; mesures `shin_l`,
  `shin_r`, `wrist_shoulder` ajoutées aux caractéristiques ; parité : 4 séries bruitées avec images manquantes
  (assis-debout) et les valeurs de mobilité de chaque répétition des scénarios.
- Écran « Tests » depuis l'accueil : compte à rebours de 5 s (horloge = temps des images), « Partez ! »,
  temps restant et nombre de levers, puis résultat et repères.
- Tests : 7 + 3 Python, 2 Dart, 2 d'écran.

## Résultat mesuré

Mobilité sur l'essai réel du 21/12 (5 squats, image la plus basse de chaque répétition) :
genou 47 à 53°, tibia 39 à 49°, buste 37 à 41°.
Assis-debout : **à mesurer** (aucun enregistrement sur une chaise). Sur la démonstration de squat, les bras
tendus vers l'avant sont bien détectés comme « bras utilisés ».

## Limites

- `arms_max` (0,6) et les seuils assis / debout ne sont pas réglés sur des données : ils dépendent de la
  hauteur de la chaise et de la vue (de profil).
- Le tableau des CDC concerne les 60 ans et plus ; c'est un repère, pas un diagnostic.
- L'inclinaison du tibia dépend de la vue (de profil seulement) et de la qualité du point de la cheville.

## Suivi dans le temps (E5)
Un test n'a d'intérêt que répété. Chaque test **terminé** est gardé dans `tests.jsonl`, sur le téléphone : date,
levers et bras utilisés, ou genou, tibia et buste au plus profond.
- Un assis-debout interrompu n'est **pas** enregistré : 9 levers en 12 s ne se comparent pas à 14 levers en 30 s.
- Bras utilisés → score 0, comme dans le protocole ; le nombre brut reste dans le fichier.
- Un changement d'angle de moins de 5° est dit « stable ». Exemple : 90° puis 87° → stable ; 90° puis 80° →
  « 10° plus profond ». Ce seuil (`chair_stand.mobility_stable_deg`) est une marge prudente pour une seule
  caméra, **pas** une précision mesurée : à remplacer par un test-retest au tournage.
- Une valeur non mesurée est absente de la courbe, jamais 0.
