# V1 — Détection de la vue (profil / face)

## Brainstorming
**Problème.** Les règles de posture dépendent de la vue : le buste se juge de profil, les genoux de face
(`FormChecker`). Aujourd'hui la vue est un choix manuel de l'utilisateur ; une erreur de choix donne de mauvais conseils.

**Idée (concept).** Une épaule vue de face est écartée de l'autre ; vue de profil, elles se recouvrent. La largeur
apparente des épaules et des hanches, rapportée à la longueur du tronc, change donc fortement avec la vue.

**Formule.** `r = (|G_épaules − D_épaules| + |G_hanches − D_hanches|) / 2 / longueur_du_tronc`,
la longueur du tronc étant la distance entre le milieu des épaules et le milieu des hanches.

**Exemple chiffré.** Tronc = 100 px, épaules écartées de 45 px, hanches de 45 px : `r = 45 / 100 = 0,45` → face.
De profil, épaules à 8 px et hanches à 6 px : `r = 7/100 = 0,07` → profil.

| Option | Pour | Contre |
|---|---|---|
| A. Rapport de largeurs (choisie) | simple, utilise des points déjà fiables, indépendant de la distance à la caméra | vue à 45° ambiguë ; faux si les épaules sont mal estimées |
| B. Profondeur z des épaules | physiquement direct | le z de ML Kit est peu fiable ; non mesuré |
| C. Asymétrie de visibilité | gratuit | les points cachés ont souvent une visibilité élevée quand même |
| D. Classifieur appris | robuste | demande des données étiquetées par vue : vos vidéos |

**Choix : A**, avec une médiane glissante (une image isolée ne décide pas), et une zone « indéterminée » entre les
deux seuils pour ne pas trancher à 45°.

## Plan
- `config/thresholds.json` : `view: {profil_max_ratio, face_min_ratio, window, min_samples}`. Valeurs de départ
  **non réglées** (géométrie du corps) ; à régler sur des données d'entraînement.
- `lab/posecoach/view.py` : `view_ratio(frame, visibility_min)` et `ViewDetector.update(frame)` → `"profil" | "face" | None`.
- Tests d'abord : exemple chiffré, point invisible → None, indéterminé, médiane contre une image aberrante, reset.
- Port Dart `app/lib/core/view.dart` + test de parité sur les fixtures Python (profil et face).
- Critère de fin : tests verts, parité, mesure sur l'essai réel (profil) ; la vue de face n'a jamais été filmée en réel :
  à mesurer.

## Réalisation / Résultat
**Fait** : `lab/posecoach/view.py`, `app/lib/core/view.dart`, clé `view` dans `config/thresholds.json`,
avertissement dans l'écran de séance si la vue détectée diffère de la vue choisie. Tests : 9 en Python, parité Dart sur
les 6 scénarios (rapport à 1e-6 et étiquette identique), test du contrôleur.

**Mesuré sur l'essai réel du 21/12 (1 personne, profil, 353 images)** : rapport médian 0,16 (min 0,08, max 0,63) ;
314 images « profil », 20 « indéterminé », 19 « face ». Ces 19 images sont toutes dans les 0,7 dernières secondes du clip ;
je n'en connais pas la cause (peut-être vous tourner vers le téléphone, non vérifié). Essai du 19/12 : 146 « profil »,
37 « indéterminé », 0 « face ».

**Limites.** Seuils de départ (0,25 / 0,45) non réglés : une seule personne, uniquement de profil, **aucune vue de face
réelle** ; la précision de la détection de face est **à mesurer**. Réglage à faire sur les données d'entraînement.
