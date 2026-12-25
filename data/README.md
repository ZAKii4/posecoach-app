# Données

Aucune vidéo dans Git. Les fichiers bruts vont dans `data/raw/` (ignoré par Git).

## Accès aux datasets publics (vérifié le 2026-11-30)

| Dataset | Accès | Taille | Licence | Ce qu'on prendrait |
|---|---|---|---|---|
| [URFD](https://fenix.ur.edu.pl/~mkepski/ds/uf.html) | direct, aucune inscription indiquée | cam0 MP4 (70) : 97,0 Mo ; cam0 RGB PNG en zip (70) : 4 489 Mo ; CSV de synchro : 0,1 Mo (mesuré par requêtes HEAD) | CC BY-NC-SA 4.0, usage académique non commercial (page officielle) | les 70 MP4 cam0 et les CSV, **environ 98 Mo** |
| InfiniteRep (officiel) | **indisponible** : `marketplace.infinity.ai` n'existe plus (NXDOMAIN) ; `toinfinity.ai/infiniterep` redirige vers `infinity.ai` | 2,5 Go annoncés (source secondaire) | CC BY 4.0 (source secondaire, page officielle illisible) | rien |
| InfiniteRep, [miroir tiers](https://huggingface.co/datasets/FatimahEmadEldin/infiniterep-physiotherapy) | direct (`gated: False`) | 1,13 Go au total ; squat : 70 archives, **137,7 Mo** (métadonnées de l'API) | `other` (`infiniterep-research-use`), déclarée par le miroir | **rien** : le miroir ne contient que des masques de segmentation (vérifié le 2026-12-20) |
| [Le2i](https://search-data.ubfc.fr/imvia/FR-13002091000019-2024-04-09_Fall-Detection-Dataset.html) ([DOI](https://doi.org/10.25666/DATAUBFC-2024-04-09)) | direct, **sans login** ; téléchargement par requêtes de plage (vérifié le 2026-12-20) | 8,95 Go, un seul zip | CC BY-NC-SA (page officielle, DOI 10.25666/DATAUBFC-2024-04-09) | **test** du détecteur de chute ; jamais pour régler un seuil |

Réserves :
- URFD : la page demande de citer Kwolek et Kepski (2014). Le contenu et la cadence des MP4 ne
  sont pas encore vérifiés.
- InfiniteRep miroir : ce n'est pas la source officielle. Ses archives s'appellent
  `*_img_labels.zip` (images et points clés d'après sa description) ; contenu non vérifié.
  Le miroir annonce 70 squats, contre 100 vidéos par exercice dans la description d'origine
  (source secondaire) : à signaler dans le rapport.

## Fiches de données

À remplir au premier usage de chaque jeu : source et licence ; nombre de personnes et de
séquences ; conditions (vue, lumière, décor) ; biais connus ; usage dans le projet.
Le jeu maison a la même fiche.

## Fiche URFD (utilisé depuis le 2026-12-13)

- Source et licence : Kwolek et Kepski (2014), CC BY-NC-SA 4.0, usage académique.
- Contenu utilisé : caméra 0, 30 chutes et 40 activités quotidiennes, 640 × 240 à 30 images/s
  (profondeur à gauche, couleur à droite).
- Conditions : intérieur ; identité des acteurs par séquence non renseignée ici.
- Biais connus : chutes jouées, peu de personnes, clips courts.
- Usage : réglage et mesure indicative du détecteur de chute (`make data`).

## Vérifications du 2026-12-20

**Le2i** (`lab/extract/le2i.py list`, lecture de l'index seulement, rien d'autre téléchargé) :
- Un zip de 8,95 Go contenant 6 zips de scènes **non compressés** et un `README.txt` :
  Coffee_room_01 (48 vidéos), Coffee_room_02 (22), Home_01 (30), Home_02 (30),
  Lecture room (27), Office (33), soit **190 vidéos** (le cahier en annonçait 191), 320 × 240
  à 25 images/s. Une vidéo pèse entre quelques dizaines et environ 120 Mo.
- **Annotations : seulement pour 4 scènes sur 6** (130 vidéos). `Lecture room` et `Office` n'en
  ont pas. Format : ligne 1 = image de début de chute, ligne 2 = image de fin, puis une boîte
  par image ; les vidéos **sans chute** n'ont pas ces deux lignes.
- Sur les 130 annotées : **127 chutes et 3 vidéos sans chute**. Le2i permet de mesurer la
  sensibilité, **pas la spécificité** ; les fausses alertes par heure viendront du jeu maison.
- Licence CC BY-NC-SA. Citer Charfi, Miteran, Dubois, Atri, Tourki, *Journal of Electronic
  Imaging* 22(4), 2013 (README de l'archive).
- Lecture à distance (`lab/extract/remote_zip.py`) : le serveur de stockage accepte les
  requêtes de plage, un lien signé dure quelques minutes et est renouvelé automatiquement.

**InfiniteRep, miroir tiers** (une archive de squat inspectée, 2,3 Mo, dans un dossier isolé) :
- 1311 images PNG de masques de segmentation (`iseg`, `cseg`), **aucune image couleur, aucun
  point clé**. Les métadonnées renvoient vers des `.mp4` du Drive de l'auteur, absents du
  miroir. **Inutilisable pour le comptage** ; l'ablation 8 (synthétique contre réel) est donc
  à retirer ou à remplacer. Non téléchargé.

## Fiche du jeu maison (à remplir après le tournage)

- Source et licence : enregistrements propres, consentement écrit.
- Personnes et séquences : ___ personnes, ___ séries.
- Conditions : vue face/profil, lumière, tenue, décor (une ligne par personne).
- Biais connus : chutes jouées par de jeunes adultes, peu de personnes, fautes imitées.
- Usage : entraînement, validation et test, répartis **par personne** (`data/splits.json`).
