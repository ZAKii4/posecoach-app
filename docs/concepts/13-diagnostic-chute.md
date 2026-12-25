# Fiche — Diagnostic des erreurs de chute et validation croisée d'un descripteur (A2)

**Intuition.** Avant de changer un détecteur, on regarde **pourquoi** il se trompe, clip par clip,
avec les signaux qu'il reçoit vraiment. Ensuite seulement, on teste une idée de correction, et on
la juge sur des clips **qui n'ont pas servi à la régler**.

> Ces deux figures montrent des images des vidéos URFD : elles ne sont pas redistribuées ici. `lab/eval/diagnose_fall_errors.py` les recrée après `make data`.

## 1. Ce que montrent les courbes (`lab/eval/diagnose_fall_errors.py`)
Signaux tracés : vitesse de descente de la hanche (déclencheur de l'impact, seuil 1,2 tronc/s),
angle du tronc, rapport largeur/hauteur de la boîte du squelette, hauteur de la hanche, état.
Figures : `urfd_false_alarms.png`, `urfd_missed_falls.png`.

- **7 fausses alertes (adl-17, 31, 32, 33, 34, 38, 39)** : la personne **s'allonge ou s'assoit
  par terre vite**. La descente culmine entre 1,23 et 1,72 tronc/s, juste au-dessus du seuil, puis
  tronc horizontal et boîte plus large que haute : c'est cinématiquement une chute lente.
  L'angle du tronc saute de 0 à 175° quand le torse est vu par le bout (épaules et hanches
  confondues) : bruit de géométrie, pas de mouvement.
- **2 chutes manquées** :
  - **fall-03** : impact à 5,73 s (pic à 1,27 tronc/s). Le tronc ne dépasse 45° qu'à la dernière image (7,0 s), après
    la fenêtre d'impact de 1 s : la personne glisse lentement ; le clip s'arrête.
  - **fall-21** : clip de 1,5 s qui s'arrête 0,2 s après l'impact, avant que la boîte devienne plus
    large que haute (0,9 < 1,0). Erreur de **troncature**, pas de détecteur.

## 2. Trois descripteurs nouveaux, mesurés sur chaque épisode
| Descripteur | Idée | ADL en erreur | Chutes détectées |
|---|---|---|---|
| pic de vitesse | une chute n'est pas freinée | 1,23 – 1,72 | 1,21 – 5,35 |
| décélération après le pic (0,3 s) | le sol arrête net | 1,6 – 4,3 /s | 1,1 – 14,3 /s |
| orientation de l'ellipse d'inertie (ACP des points) | corps couché = axe horizontal | 20 – 87° | 6 – 88° |

Les plages se **chevauchent** : fall-06 (1,21) et fall-11 (1,44) descendent moins vite que la
plupart des fausses alertes.

## 3. Validation stricte (`lab/eval/fall_descriptors.py`)
Le seuil de la porte ajoutée est choisi sur une moitié des clips (tirage stratifié chutes/ADL) et compté
sur l'autre, puis les rôles sont inversés. On répète sur 200 tirages. Critère « sécurité
d'abord » : le seuil le plus haut qui ne fait manquer **aucune** chute d'entraînement (une fausse
alerte s'annule avec « Je vais bien », une chute manquée non).

| Règle | Sensibilité [IC 95 % Wilson] | Spécificité [IC 95 % Wilson] |
|---|---|---|
| détecteur actuel | 93,3 % [78,7 ; 98,2] | 82,5 % [68,0 ; 91,3] |
| + pic de vitesse | 86,9 % [70,3 ; 94,7] | 87,4 % [73,9 ; 94,5] |
| + décélération | 86,9 % [70,3 ; 94,7] | 86,0 % [70,9 ; 92,9] |
| + ellipse | 86,9 % [70,3 ; 94,7] | 85,1 % [70,9 ; 92,9] |

**Décision : aucun descripteur retenu.** Sur des clips jamais vus, chaque porte coûte environ
6 points de sensibilité pour 3 à 5 points de spécificité. Les intervalles se recouvrent largement
(30 chutes, 40 ADL) : rien ne prouve un gain, et le coût porte sur ce qui compte le plus. Le
détecteur reste identique en Python et en Dart. Un réglage sur les 70 clips entiers aurait
« trouvé » 100 % de spécificité : c'est exactement le sur-ajustement que la validation croisée
démasque.

**Exemple chiffré du piège.** Avec le seuil de vitesse à 1,75, les 70 clips donnent 40/40 ADL
justes, mais fall-06, fall-07 et fall-11 manquées (25/30) : on échange 7 fausses alertes
annulables contre 3 chutes manquées.

## 4. Le2i : le test final, prêt en une commande
- Extraction : `PYTHONPATH=lab uv run python lab/extract/le2i.py extract`. Chaque vidéo est lue à
  distance, ses squelettes sont écrits en CSV avec les images de chute annotées, puis la vidéo est
  supprimée.
- Évaluation : `PYTHONPATH=lab uv run python lab/eval/eval_fall_le2i.py`. Elle donne la
  sensibilité (Wilson), les **fausses alertes par heure** avant la chute (Le2i n'a que 3 clips sans
  chute) et le délai entre le début annoté et l'impact.
- Testé sans le jeu de données (`tests/test_le2i.py`), **non exécuté** : résultat **à mesurer**
  une seule fois, après le gel.
