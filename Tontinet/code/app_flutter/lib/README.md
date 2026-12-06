# app_flutter/lib/ — le code de l'application

Le principe : **tout passe d'abord par la base locale**. Une saisie est écrite sur le
téléphone (état « en attente »), puis le synchroniseur l'envoie quand il peut. Les écrans
ne parlent jamais directement au réseau.

| Fichier | Rôle | TP |
|---|---|---|
| `main.dart` | démarrage, choix de l'espace (membre ou collecteur), onglets, bandeau réseau ; synchro au retour au premier plan | TP5 q6, TP6 q4 |
| `modeles.dart` | `Cotisation` : identifiant UUID créé sur le téléphone (RG3), état local (en attente, synchronisée, rejetée) | TP6 |
| `stockage.dart` | base SQLite locale **chiffrée** : cotisations (= file d'envoi), modifications de fiches, notifications, tontines en cache, réglages | TP6 q1, RG7 |
| `coffre.dart` | stockage sécurisé du système (Keystore, Keychain, libsecret) : jetons de session et clé de la base | TP7 |
| `api.dart` | client REST en HTTPS (seule l'AC du projet est acceptée), délai 5 s, jetons et rafraîchissement | TP5 q3, TP7 |
| `synchro.dart` | synchroniseur : une synchro à la fois, envoi dans l'ordre de saisie, arrêt au premier échec réseau, recul 2 → 64 s | TP6 q3-4 |
| `collecte.dart` | état partagé des écrans du collecteur : qui a payé, montant collecté, réseau, solde du serveur en cache | TP6 q2, q5 |
| `membre.dart` | portail membre : activation, lecture de `/membre/moi`, abonnement MQTT, notifications sans doublon | RG6 |
| `reglement.dart` | texte du règlement intérieur, complété avec la tontine (montant, fréquence), et son empreinte SHA-256 | — |
| `theme.dart` | couleurs (clair et sombre), montants « 20 000 F », code de reçu, avatars | — |
| [`ecrans/`](ecrans/README.md) | les écrans | — |

## Le trajet d'une cotisation

1. Le collecteur touche le membre, puis « Confirmer » (`ecrans/accueil.dart`).
2. `stockage.dart` écrit la cotisation avec un UUID neuf, état « en attente ». Rien n'est
   perdu si le réseau est coupé ou si l'application est tuée.
3. `synchro.dart` l'envoie par `api.dart` : `PUT /cotisations/{id}`.
   - `200` → « synchronisée » (« renvoi reconnu » si le serveur répond `doublon: true`) ;
   - `404`, `409`, `422` → « rejetée » avec le motif, on passe à la suivante ;
   - réseau coupé, délai dépassé, `5xx` → arrêt, nouvel essai dans 2, 4, 8… 64 s.
4. Renvoyer la même cotisation (réponse perdue, application tuée) ne la compte pas deux fois :
   le serveur reconnaît l'identifiant.
