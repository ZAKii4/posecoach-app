# F6 — Revue après la séance : meilleure et pire répétition

Lot 2 de l'étude de l'existant. Metric VBT montre la vidéo
de chaque série ; PoseCoach ne garde aucune vidéo, il **rejoue le squelette**, et compare la répétition à
travailler à la meilleure grâce au fantôme (V4).

## Brainstorming

| Question | Options | Choix et raison |
|---|---|---|
| Que rejouer ? | toute la séance ; **deux répétitions** | la meilleure et celle à travailler : c'est ce qu'un coach montre |
| Garder les images ? | écrire sur le téléphone ; **mémoire seulement** | aucune donnée de plus stockée ; tout disparaît en quittant le bilan |
| « Meilleure » | la plus profonde ; **la plus régulière parmi les propres** | note DTW de V3 ; sans note (moins de 3 répétitions), la plus grande amplitude (F2) |
| « À travailler » | la moins régulière ; **non comptée d'abord, puis le plus d'erreurs** | c'est ce qui a coûté une répétition ; si tout est propre, la moins régulière |
| Comparer | côte à côte ; **superposées** | le fantôme bleu de la meilleure, à la même phase, placé sur la personne (normalisation de V4) |

## Concept

Pour chaque image de la répétition à travailler : son angle de comptage et sa phase (avant, au ou après son
minimum) choisissent l'image de la meilleure répétition à la même phase (`pick` de V4) ; celle-ci est
normalisée (origine = hanches, unité = tronc) puis replacée sur la personne (`place`).

**Vérification** : une répétition comparée à elle-même place le fantôme exactement sur le squelette (écart
≤ 1e-9 de l'image, test `a clip compared with itself…`).

## Réalisation

- `app/lib/session/review.dart` : `ReviewClip`, `SessionReview.choose`, `ghostTrack` ;
  `SessionController.review()` (images de chaque tentative, mémoire seulement).
- Bilan : « Revoir la meilleure (n°3) » et « Revoir celle à travailler (n°2), comparée à la meilleure ».
- `ReviewScreen` : rejeu en boucle au temps réel ou au ralenti ×0,5, fantôme bleu, amplitude, tempo, trajet,
  conseils.
- Tests : 6 de logique (`test/session/review_test.dart`), 1 d'écran.

## Résultat

Sur le scénario de parité « squat » de profil (n°1 comptée avec « tronc », n°2 non comptée, n°3 propre) :
meilleure = n°3, à travailler = n°2. Sur l'iPhone : **à vérifier**.

## Limites

- Le choix dépend des règles de posture, pas encore réglées sur des données réelles.
- Seules les 8 dernières secondes d'images sont gardées pendant la séance : une répétition plus longue serait
  coupée (aucune ne l'est sur les essais réels : 1,2 à 1,3 s).
