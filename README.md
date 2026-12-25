# PoseCoach

**Un coach sportif et un détecteur de chute sur iPhone, avec une seule caméra.**

PoseCoach suit trois exercices (squat, dips, jump squat) : l'application compte les répétitions, signale les fautes de posture et peut alerter en cas de chute. L'analyse se fait sur le téléphone : aucune image n'est enregistrée ni envoyée.

*PoseCoach is an iPhone app that counts squats, dips and jump squats, checks posture and detects falls from a single camera, on device. Google ML Kit gives 33 body landmarks; everything after that (repair, filtering, geometry, counting, evaluation) is this project.*

<p>
<img src="docs/figures/app/app_session_hud.png" width="230" alt="Séance de squat : squelette, angle du genou et compteur">
<img src="docs/figures/app/app_bilan.png" width="230" alt="Bilan de la série">
<img src="docs/figures/app/app_fall_confirming.png" width="230" alt="Explication de la détection de chute">
</p>

*Écrans de l'application avec des données simulées.*

## Comment ça marche

```mermaid
flowchart LR
  A[Image] --> Q[Contrôle<br/>lumière, netteté]
  A --> P[ML Kit<br/>33 points]
  P --> G[Garde<br/>répare le squelette]
  G --> E[One Euro<br/>lisse]
  E --> F[Angles<br/>et incertitude]
  F --> C[Compter,<br/>corriger]
  P --> D[Détecter<br/>une chute]
```

| Étape | Méthode |
|---|---|
| Contrôler l'image | moyenne des gris, variance du Laplacien |
| Réparer les points | inversion gauche/droite, points aberrants |
| Lisser | One Euro, comparé à Kalman et à une moyenne mobile |
| Mesurer | angle par produit scalaire, en pixels ; incertitude par jacobien |
| Compter | médiane de 3, puis automate à deux seuils (hystérésis) |
| Comparer les répétitions | alignement temporel dynamique (DTW) |
| Reconnaître l'exercice | 10 descripteurs de mouvement, régression logistique |
| Détecter une chute | descente rapide, corps couché, immobilité |

Le laboratoire est en **Python**, l'application en **Dart/Flutter**. Des fixtures générées par Python vérifient que les deux donnent les mêmes résultats, et tous les seuils sont dans [`config/thresholds.json`](config/thresholds.json).

## Résultats

| Mesure | Résultat | Données |
|---|---|---|
| Chutes détectées | 28 / 30 | vidéos publiques URFD |
| Activités normales sans alerte | 33 / 40 | vidéos publiques URFD |
| Tremblement de l'angle avec One Euro | 1,59° → 0,60°, retard de 17 ms | simulation |
| Inversions gauche/droite corrigées | 100 % | simulation, 60 clips |
| Reconnaissance de l'exercice (F1) | 0,981 | personnes simulées |

![Comparaison des filtres sur un signal synthétique](docs/figures/ablation_filters.png)

## Limites

- Les seuils de chute ont été réglés sur les mêmes vidéos URFD : ces chiffres sont optimistes. La spécificité (82,5 %) est sous la cible de 95 %.
- Seul le squat a été essayé en réel, avec une seule personne. Les dips et le jump squat sont testés en simulation.
- La reconnaissance de l'exercice est un prototype entraîné sur des données simulées.
- Une seule personne est suivie. L'angle devient peu fiable si la caméra s'éloigne du profil de plus de 20°.
- PoseCoach **n'est pas un dispositif médical** et ne remplace pas une téléassistance.

## Lancer le projet

**Laboratoire** (Python 3.11, [`uv`](https://docs.astral.sh/uv/)) :

```sh
uv sync
uv run pytest -q
make data   # télécharge URFD (environ 100 Mo)
make eval
```

**Application** (Flutter, Xcode, iPhone) :

```sh
cd app
./tool/download_mlkit_bundles.sh   # une seule fois : modèles ML Kit
flutter pub get
flutter test
flutter run --release              # choisir d'abord son équipe de signature dans Xcode
```

## Organisation

| Dossier | Contenu |
|---|---|
| `app/` | application Flutter (iOS) |
| `lab/` | laboratoire Python : modules, entraînement, évaluation |
| `config/` | seuils partagés par Python et Dart |
| `tests/` | tests du laboratoire |
| `docs/concepts/`, `docs/vision/` | explication des méthodes |
| `docs/results/`, `docs/figures/` | résultats et figures |

Aucune vidéo ni aucun enregistrement de personne n'est dans ce dépôt.

## Contexte et crédits

Projet académique de vision par ordinateur réalisé en équipe à l'EMSI.

- Points du corps : [ML Kit](https://developers.google.com/ml-kit/vision/pose-detection) et [MediaPipe](https://developers.google.com/mediapipe), Google. ML Kit peut transmettre des mesures techniques d'usage, jamais d'image.
- Chutes : [URFD](https://fenix.ur.edu.pl/~mkepski/ds/uf.html), Kwolek et Kepski (2014), CC BY-NC-SA 4.0. Les vidéos ne sont pas redistribuées ici.
- Filtre : One Euro, Casiez, Roussel et Vogel (2012).
