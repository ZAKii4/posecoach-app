# Vision : backlog et méthode

Chaque tâche a son fichier `Vxx-nom.md` avec toujours les mêmes parties :
**Brainstorming** (options, avantages, risques, choix et pourquoi) → **Plan** (fichiers, fonctions, tests, critère de fin)
→ **Réalisation** (ce qui est fait, commit) → **Résultat mesuré** (chiffres réels, limites).

Règles : le squelette (`PoseFrame`) est la seule entrée ; aucun seuil en dur (`config/thresholds.json`) ; Python et
Dart donnent les mêmes sorties ; tests d'abord ; aucun chiffre non mesuré (« à mesurer »).

| # | Tâche | Concept de vision | État |
|---|---|---|---|
| V1 | Détection de la vue (profil / face) | géométrie projective : largeur apparente des épaules et des hanches | fait (seuils à régler sur données réelles) |
| V2 | Hauteur de saut | balistique : h = g·T²/8 depuis le temps de vol (sans échelle en pixels) | fait (non validé sur de vrais sauts) |
| V3 | Note de répétition par DTW | alignement temporel de séries, score sur 100 | fait (régularité, non validée contre un jugement humain) |
| V4 | Fantôme (squelette de référence en surimpression) | normalisation de pose par similarité (origine hanches, unité tronc) | fait (rendu non vérifié sur l'iPhone) |
| V5 | Contrôle d'image pendant la séance (luminosité, netteté, cadrage) | conversion en gris, variance du Laplacien | fait (seuils à régler sur l'iPhone) ; conforme : `PoseFrame.quality` est prévu par la conception |
| F2 | Tempo et amplitude de chaque répétition (lot 1) | phases de la courbe d'angle, bande du bas | fait (non comparé à un chronométrage externe) |
| F3, F4 | Mode strict ; objectif, séries, repos, séries d'affilée (lot 1) | règles de séance (pas de vision) | fait (non essayé sur l'iPhone) |
| F1 | Historique et progression (lot 1) | stockage local du bilan (pas de vision) | fait (non essayé sur l'iPhone) |
| F5 | Trajectoire des épaules et des hanches (lot 2) | repère lié aux chevilles, en longueurs de tronc | fait (aucun seuil : mesure seulement) |
| F8 | Mode dégradé si l'iPhone est trop lent (lot 2) | cadence d'analyse sur fenêtre glissante, hystérésis | fait (non vu sur un iPhone lent réel) |
| F6 | Revue après la séance : meilleure et pire répétition (lot 2) | rejeu du squelette, fantôme V4 phase par phase | fait (non essayé sur l'iPhone) |
| F7 | Démonstration animée (lot 2) | cinématique directe, parabole du saut, cibles tirées des seuils | fait (notée parfaite par l'app ; saut 0,194 m pour 0,196) |
| F9 | Tests : assis-debout 30 s (CDC STEADI), mobilité en squat profond (lot 3) | états assis / debout filtrés, distance poignets-épaules, inclinaison du tibia | fait (assis-debout à mesurer sur une vraie chaise) |
| F10 | Progression adaptative (lot 3) | règle de surcharge progressive sur les mesures (pas de vision) | fait |
| F11 | Après une chute : compte à rebours, voix, appel d'un contact (lot 3) | suite de la détection de chute (pas de nouvelle vision) | fait (appel non essayé sur l'iPhone) |
| V6 / A6 | Reconnaissance de l'exercice | descripteurs de fenêtre, régression logistique, température | fait en **prototype synthétique** (F1 0,981 simulé) ; à ré-entraîner après le tournage |
| A1 | Filtre One Euro et ablation équitable des filtres | filtrage adaptatif, compromis gigue / retard | fait (`docs/concepts/10-one-euro-filter.md`) |
| A2 | Diagnostic des erreurs de chute | courbes cinématiques, ellipse d'inertie, validation croisée | fait, aucun descripteur retenu (`13-diagnostic-chute.md`) |
| A3 | ML Kit contre MediaPipe | corrélation croisée, Bland-Altman | outil prêt, mesure réelle à faire (`14-comparaison-extracteurs.md`) |
| A4 | Comptage : trois méthodes | proéminence, autocorrélation | fait (`11-comptage-comparaison.md`) |
| A5 | Biomécanique 2D et score | centre de masse de Winter, base d'appui, symétrie | fait (`12-biomecanique-2d.md`) |
| B1 | Squelette augmenté | arcs, jauge, centre de masse, placement | fait (rendu à voir sur l'iPhone) |
| D1 | Garde du squelette | appariement gauche/droite, prédiction à vitesse constante, longueurs d'os | fait, branchée (`16-garde-squelette.md`) |
| D2 | Angle 3D par raccourcissement | géométrie projective (Taylor 2000) | étude faite, app laissée en 2D (`22-reconstruction-3d-taylor.md`) |
| D3 | Incertitude d'un angle | propagation au premier ordre (jacobien) | fait, affichée `± σ°` (`17-incertitude-jacobien.md`) |
| D4 | Vitesse de remontée | Savitzky-Golay contre différences finies | fait : découpage par bande retenu, SG non porté (`20-savitzky-golay.md`) |
| D5 | Lissage hors ligne | Rauch-Tung-Striebel | étude faite, non porté (`21-lissage-rts.md`) |
| D6 | Répétition atypique | distance de Mahalanobis | fait, badge au bilan (`18-anomalie-mahalanobis.md`) |
| R2 | Commande gestuelle | geste tenu à partir du squelette | fait (`19-controle-gestuel.md`) ; à essayer sur l'iPhone |
| R3 / R4 / R5 | Guide de tempo, circuits guidés, radar et carte des articulations | interface (pas de nouvelle vision) | fait (à voir sur l'iPhone) |

Ordre : V1 → V2 → V3 → V4 (faisables avec le squelette seul), V5 et V6 selon vos réponses.
