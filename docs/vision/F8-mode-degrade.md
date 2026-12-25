# F8 — Mode dégradé quand l'iPhone est trop lent

Lot 2 de l'étude de l'existant. TRAI Vision coupe le
contrôle de forme sur un appareil lent et le dit à l'utilisateur ; PoseCoach fait de même, à partir de la
cadence réellement analysée.

## Brainstorming

| Question | Options | Choix et raison |
|---|---|---|
| Que mesurer ? | cadence de la caméra ; **images analysées par seconde** | c'est ce que reçoivent le compteur et les règles (les images sans personne comptent aussi : elles ont été analysées) |
| Sur quelle durée ? | instantané ; **fenêtre de 2 s** | une image lente isolée ne doit rien couper ; aucune décision avant une fenêtre pleine |
| Seuils | au jugé ; **dérivés de la configuration** | comptage : `median_window / min_rep_s` = 3 / 0,4 = **7,5 img/s** (en dessous, la répétition la plus courte a moins d'images que la fenêtre médiane) ; posture : **9 img/s**, 10 % sous les 10 img/s des scénarios de parité où toutes les règles sont vérifiées |
| Clignotement | aucun ; **hystérésis** | sortir d'un niveau dégradé demande 1,2 × son seuil (`recover_ratio`) |
| Mode strict | garder ; **suspendre** | sans règles de posture, « propre » ne veut plus rien dire ; l'écran le dit |
| Caméra en pause | lire un trou comme de la lenteur ; **repartir à zéro** | un trou plus long que la fenêtre commence une nouvelle fenêtre |

## Réalisation

- `app/lib/core/performance.dart` (`PerformanceMonitor`, niveaux `normal`, `noForm`, `tooSlow`) ; seuils dans
  `config/thresholds.json` (`performance`).
- Séance : règles de posture coupées en `noForm` et `tooSlow` ; message « iPhone trop lent (6 img/s) :
  conseils de posture coupés » ; bilan : nombre de tentatives sans contrôle de posture.
- Tests : 4 unitaires (`test/core/performance_test.dart`), 2 de séance, 1 d'écran.

## Résultat mesuré

Cadence réelle de l'iPhone (essais du 19/12 et du 21/12) : **25,0 et 25,2 img/s** en médiane, jamais
moins de 21 img/s entre deux images. Le mode dégradé ne se déclenche donc pas sur cet iPhone. Il est vérifié
sur des rejeux sous-échantillonnés (5 et 3 img/s).

## Vérification par simulation (session 5)

`lab/eval/operating_envelope.py` fait varier la cadence sur des mouvements à vérité connue
([fiche 23](../concepts/23-enveloppe-operationnelle.md)). Comptage de squats rapides : 2,1 % d'erreur à
7,5 img/s, 25,4 % à 6. Posture : 100 % de squats bien jugés à 9 img/s, mais 87,9 % des jump squats. Le seuil
de 7,5 est confirmé ; celui de 9 l'est pour le squat et reste un peu permissif pour le saut.

## Limites

- Le seuil de posture (9 img/s) vient des scénarios synthétiques, pas d'un iPhone lent réel : **à mesurer**
  sur un appareil plus ancien, un second iPhone par exemple.
- Seul Dart est concerné : le laboratoire Python lit des enregistrements, il n'est jamais « lent ».
