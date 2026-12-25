# Fiche — Compter des répétitions : automate, pics, autocorrélation (A4)

**Intuition.** Trois façons de compter des squats sur la courbe de l'angle du genou :
1. **Automate à hystérésis** (notre méthode, `posecoach/reps.py`) : un état (haut, descente, bas,
   montée) qui change seulement quand l'angle franchit des seuils écartés ; il compte **en direct**.
2. **Détection de pics** : compter les creux assez profonds. La **proéminence** d'un creux est sa
   profondeur sous le plus bas des deux sommets qui l'entourent (comme en topographie).
3. **Autocorrélation** : un mouvement répété ressemble à lui-même décalé d'une période T ; on
   cherche T, puis on compte combien de périodes tiennent dans la partie en mouvement.

**Formules.**
- proéminence d'un minimum `i` : `min(max gauche, max droite) − angle(i)`, chaque côté s'arrêtant
  au premier point plus bas que `angle(i)` ;
- autocorrélation normalisée : `r(k) = Σ x(n) x(n+k) / Σ x(n)²` avec `x` la courbe centrée ; T = le
  décalage du plus haut maximum local de `r` entre 0,6 s et 5 s (affiné par une parabole) ;
- nombre : chaque répétition passe une demi-période sous le milieu de l'amplitude, donc
  `n = round(durée sous le milieu / T − 0,5) + 1`.

**Exemple chiffré.** Courbe `170, 130, 90, 120, 150` : le creux 90 a pour sommets 170 et 150, sa
proéminence vaut 150 − 90 = 60°. Six squats de 1,6 s : la première image sous le milieu est à
T/4 du début, la dernière à 5T + 3T/4, soit 5,5 T : n = round(5,5 − 0,5) + 1 = 6.

## Comparaison (`lab/eval/compare_counting.py`, figure `docs/figures/counting_methods.png`)

Même série d'angles pour les trois méthodes, 25 images/s, vérité connue (8 répétitions). Les
baselines ont leur propre grille, réglée sur 10 tirages (critère : MAE normalisée moyenne),
rapportées sur 50 autres tirages par situation. L'automate garde les seuils de l'app.

| Situation (50 tirages) | Automate | Pics (proéminence 75°, 1,2 s) | Autocorrélation |
|---|---|---|---|
| propre | 0,000 (100 % exacts) | 0,000 (100 %) | 0,000 (100 %) |
| bruit 6° | 0,000 (100 %) | 0,000 (100 %) | 0,000 (100 %) |
| 3 % d'images aberrantes | 0,003 (98 %) | 0,062 (52 %) | 0,018 (86 %) |
| pauses de 0,5 à 4 s | 0,000 (100 %) | 0,000 (100 %) | 0,205 (22 %) |
| 4 squats partiels mêlés (à ne pas compter) | 0,000 (100 %) | 0,000 (100 %) | 0,375 (0 %) |
| tempo de 1 à 3,5 s | 0,000 (100 %) | 0,010 (92 %) | 0,110 (48 %) |
| 10 % d'images manquantes | 0,000 (100 %) | 0,000 (100 %) | 0,000 (100 %) |
| **moyenne** | **0,000** | 0,010 | 0,101 |

Réel (chaîne de l'app, filtre compris) : 21/12, 5 comptés par les trois méthodes ; 19/12
(immobile), 0 pour les trois.

**Lecture.** L'autocorrélation suppose un mouvement régulier : les pauses, le tempo variable et
les squats partiels la mettent en défaut. Les pics, une fois réglés, font presque aussi bien que
l'automate, mais **hors ligne** (il faut la série entière) et avec une proéminence de 75° proche
de l'amplitude des squats simulés (80 à 95°) : un squat réel moins profond serait manqué.
L'automate compte en direct, rejette les partiels par construction et ne dépend que de seuils
d'angle lisibles.

**Limites.** Les situations sont synthétiques et écrites par nous ; l'automate a été conçu en
pensant à elles (biais de conception possible). Le jeu maison tranchera.

**Questions.** Pourquoi l'autocorrélation ne peut-elle pas rejeter un squat partiel ? Que faudrait-il
pour que la détection de pics fonctionne en direct ?
