# F11 — Après une chute : compte à rebours et appel d'un contact

Lot 3 de l'étude de l'existant. Après une chute brutale,
l'Apple Watch lance un compte à rebours de 30 s puis appelle les secours si la personne ne répond pas. La
détection de chute de PoseCoach est faite (M9) ; ce lot ajoute ce qui se passe **après** l'alerte.

## Brainstorming

| Option | Pour | Contre | Choix |
|---|---|---|---|
| Appeler les secours automatiquement | comme l'Apple Watch | impossible à rendre fiable dans le projet ; une fausse alerte a un coût réel | **non** |
| Envoyer un SMS en arrière-plan | discret | iOS ne le permet pas sans l'utilisateur ; il faudrait un service en ligne | non |
| **Compte à rebours, puis ouvrir l'appel d'un contact choisi** | iOS demande toujours confirmation : jamais d'appel tout seul ; aucun serveur | si la personne ne peut pas toucher l'écran, l'appel n'est pas passé | **oui**, et la limite est dite |

## Réalisation

- `emergency` dans `config/thresholds.json` : `call_countdown_s` 30 (comme l'Apple Watch), `voice_every_s` 10.
- Écran de surveillance : champ « Contact d'urgence » (numéro nettoyé et vérifié : 6 à 15 chiffres, « + »
  facultatif), gardé **sur le téléphone seulement** (`contact.json` dans les documents de l'app).
- À l'alerte : « Appel de votre contact dans 25 s », voix toutes les 10 s, boutons « Je vais bien » (annule) et
  « Appeler maintenant » ; à zéro, l'écran d'appel d'iOS s'ouvre vers le contact (`url_launcher`, lien `tel:`).
- Tests : 2 sur le numéro et le fichier, 3 d'écran (appel ouvert après 30 s, annulé par « Je vais bien »,
  numéro faux refusé).

## Résultat

Vérifié par les tests sur le scénario de parité « chute immobile ». Sur l'iPhone : **à vérifier** (l'ouverture
de l'écran d'appel n'a pas été essayée).

## Limites

- **Ce n'est pas un dispositif d'urgence** : iOS demande de confirmer l'appel. Si personne ne touche l'écran,
  personne n'est appelé. Le message de l'écran le dit.
- L'application doit rester ouverte et l'écran allumé (la surveillance garde l'écran éveillé).
