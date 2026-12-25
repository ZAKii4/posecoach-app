# V3 — Note de régularité par DTW

## Brainstorming
**Problème.** Compter ne dit pas si la répétition est « propre ». Une note par répétition motive et repère la dérive
(fatigue, perte de contrôle).

**Concept (alignement temporel).** Deux répétitions identiques mais plus ou moins rapides ne se superposent pas point à point.
La DTW (Dynamic Time Warping) cherche l'alignement qui minimise l'écart cumulé :
`D(i,j) = d(a_i, b_j) + min(D(i−1,j), D(i,j−1), D(i−1,j−1))`, dans une bande de Sakoe-Chiba. La distance normalisée
(coût moyen par paire alignée, en degrés) devient une note : `note = 100·exp(−distance / échelle)`.

**Exemple chiffré.** Deux courbes de genou qui diffèrent de 5° en moyenne après alignement, échelle 15° :
`100·exp(−5/15) = 71,7`. Identiques : 100. Écart de 30° : 13,5.

**Quelle référence ?** Sans vidéo d'un expert, inventer un « bon » squat serait faux.
| Option | Pour | Contre |
|---|---|---|
| A. Médoïde des répétitions précédentes de la séance (choisie) | honnête, aucune donnée externe, détecte les dérives | mesure la **régularité**, pas la technique : si toutes les répétitions sont mauvaises, la note est haute |
| B. Modèle idéal fixe | note absolue | demande des données d'experts : indisponible |
| C. Meilleure répétition passée | simple | sensible à une répétition aberrante |

**Choix : A.** Le médoïde (la répétition la plus proche de toutes les autres) résiste à une répétition aberrante.
Les deux premières répétitions n'ont pas de note (pas assez de référence). Chaque courbe est rééchantillonnée à `points`
valeurs pour borner le calcul (n² cellules). La note est nommée « régularité » partout dans l'interface.

## Plan
- Config : `rep_quality: {points, band_ratio, scale_deg, min_reference}` (valeurs de départ **non réglées**).
- `lab/posecoach/rep_quality.py` : `resample`, `RepQualityMonitor.update(event, exercise)` → `RepQuality(score, distance)` ou None.
- Tests d'abord : rééchantillonnage exact, identiques → 100, plus un écart est grand plus la note baisse, médoïde robuste, None au début.
- Port Dart (`dtw.dart` + `rep_quality.dart`) avec parité à 1e-6, branché dans `SessionRep` et le bilan.
- Critère de fin : tests verts et parité. **Aucune validation** que la note reflète la qualité perçue : à mesurer (corrélation avec
  un jugement humain sur vos vidéos).

## Réalisation / Résultat
**Fait** : `lab/posecoach/rep_quality.py`, `app/lib/core/dtw.dart`, `app/lib/coaching/rep_quality.dart`, clé `rep_quality`
dans la config ; note affichée après chaque répétition et « régularité moyenne » au bilan. 8 tests Python ; parité Dart à 1e-6
sur 6 courbes de longueurs et de profondeurs différentes (score et distance).

**Mesuré sur l'essai réel du 21/12 (1 personne, 5 squats)** : répétitions 1-2 sans note (pas de référence), répétition 3 :
85,7 (écart moyen 2,3°), 4 : 90,1 (1,6°), 5 : 89,6 (1,6°). La série est régulière ; cela ne montre pas que la note reflète la
qualité perçue.

**Limites.** C'est de la **régularité**, pas de la technique : une série régulièrement mauvaise a une note haute. Échelle de
15° et bande de 20 % non réglées (une personne). Corrélation avec un jugement humain : **à mesurer**.
