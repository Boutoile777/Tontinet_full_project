# app_flutter/ — application mobile TontiNet (jalon J3)

Application Flutter à **deux espaces** :

- **collecteur** : enregistre les cotisations payées en espèces, **même sans réseau**, et
  les synchronise sans doublon avec le service réparti (TP5, TP6) ; inscrit les membres ;
- **membre** : suit ses tontines en lecture seule et reçoit ses notifications (RG6).

Elle tourne sur Android et en version bureau Linux (celle utilisée pour les démonstrations).

## Contenu du dossier

| Élément | Rôle |
|---|---|
| [`lib/`](lib/README.md) | le code de l'application (base locale, synchronisation, API, portail membre) |
| [`lib/ecrans/`](lib/ecrans/README.md) | les écrans |
| [`test/`](test/README.md) | tests rapides (serveur simulé) et un essai contre la vraie grappe |
| [`integration_test/`](integration_test/README.md) | essais sur la vraie application Linux (mode avion, portail membre) |
| [`assets/`](assets/README.md) | certificat de l'AC du projet, seul certificat accepté |
| `REPONSES.md` | tableau des essais hors connexion demandé au TP6 (jalon J3) |
| `pubspec.yaml` | dépendances (sqlite3mc, mqtt_client, flutter_secure_storage, http…) |
| `android/`, `linux/` | projets natifs générés par Flutter pour chaque plateforme |
| `build/` | généré par la construction |

## Interface

- **Bandeau réseau** toujours visible : vert « Tout est envoyé », ocre « N en attente · envoi… »,
  terracotta « Hors ligne · N en attente · essai dans X s ». Couleur, icône et texte ensemble.
- **Saisie en 2 gestes** : toucher le membre dans « À encaisser », puis « Confirmer ». Le montant
  est celui de la tontine (RG1), rien à taper.
- **Reçu** : un code court (`4B27-C7CE`, début de l'identifiant unique) à montrer au membre.
- **Tour en un coup d'œil** : anneau « 7/10 membres », montant collecté, bénéficiaire.
  Le dernier état connu du serveur est gardé en cache et complété par les saisies locales.

## Connexion (TP7)

- Au premier lancement : **adresse e-mail** (c'est l'identifiant du collecteur) et **mot de passe** remis par
  l'organisatrice. Un mot de passe
  provisoire doit être remplacé tout de suite (8 caractères au moins).
- **Mot de passe oublié ?** prévient l'organisatrice, qui remet un nouveau mot de passe provisoire.
- Les jetons sont gardés dans le **stockage sécurisé du système** (`flutter_secure_storage` :
  Keystore Android, Keychain iOS, libsecret sous Linux), jamais dans SQLite (`lib/coffre.dart`).
- La session reste ouverte hors ligne : le jeton d'accès (15 min) est renouvelé automatiquement avec
  le jeton de rafraîchissement (30 jours) à la synchronisation suivante. Si le serveur refuse la session
  (déconnexion ailleurs, mot de passe réinitialisé), l'écran de connexion revient ; les saisies en
  attente restent sur le téléphone et partent après reconnexion.
- **Mon compte → Se déconnecter** : session révoquée côté serveur, jetons effacés du téléphone.
- Sous Linux, la construction demande `sudo apt install libsecret-1-dev`.

## Base locale chiffrée (RG7 sur le téléphone)

La base contient les noms, numéros et NPI des membres : elle est chiffrée en entier.
- Moteur : `package:sqlite3` embarque **SQLite3 Multiple Ciphers** au lieu de SQLite
  (`hooks: user_defines: sqlite3: source: sqlite3mc` dans `pubspec.yaml`) ; même moteur
  sur Android et Linux (`sqflite_common_ffi`).
- Clé : 32 octets aléatoires créés au premier lancement (`cleDeLaBase`, `lib/coffre.dart`),
  gardés dans le stockage sécurisé du système, jamais dans le fichier. Donnée par `PRAGMA key`
  avant toute lecture ; une mauvaise clé empêche l'ouverture.
- Une base en clair d'une version précédente est chiffrée sur place (`PRAGMA rekey`) à la
  première ouverture, sans perdre les saisies en attente.
- La déconnexion n'efface pas la clé : les saisies en attente doivent rester lisibles.
- Vérifié par `test/chiffrement_test.dart` (aucun nom, numéro ni NPI lisible dans le fichier).

## Deux espaces : membre et collecteur

Au premier lancement, l'application demande « Je suis membre » ou « Je suis collecteur »
(`lib/ecrans/portail_membre.dart`, choix gardé sur le téléphone ; on peut passer de l'un à
l'autre depuis l'écran de connexion).

**Espace membre** (`lib/membre.dart`, `lib/ecrans/espace_membre.dart`) — lecture seule :
- première fois : téléphone + NPI (ceux donnés au collecteur), puis mot de passe choisi ;
- quatre onglets : **Accueil** (tour en cours, ma cotisation, mon tour, dernières nouvelles),
  **Mes tours** (frise de tous les tours, mes reçus), **Notifications**, **Profil** (ma fiche,
  apparence, mot de passe, déconnexion) ;
- **Notifications** (RG6) : cotisation enregistrée, c'est votre tour, bénéficiaire désigné, fiche
  modifiée. Abonnement MQTT sur TLS avec le compte du membre, à SES sujets seulement ; bandeau à
  l'arrivée, liste gardée dans la base chiffrée, sans doublon (`id_evenement`) ;
- jetons dans le coffre (`membre_acces`, `membre_rafraichissement`) ; la déconnexion efface les
  notifications du téléphone.

Essai sur la vraie application et le vrai courtier :
`flutter test integration_test/portail_membre_test.dart -d linux` (après `scripts/demo_j2.py`).

## Rôles

- **Collecteur** (cette application) : inscrit les participants tant que la tontine n'est pas
  lancée, encaisse les cotisations, corrige les fiches, **signale** les problèmes.
- **Membre** (espace membre) : consulte ses tontines et reçoit ses notifications ; ne saisit rien.
- **Organisatrice** (hors de cette application : tableau de bord web `../tableau_de_bord/`, ou
  `../scripts/organisatrice.py`) : crée les tontines et les comptes des collecteurs, leur confie des
  tontines, lance la tontine, **tranche les conflits**, suit la collecte.

Le collecteur ne voit pas l'adresse du service : elle est fixée à la construction
(`flutter build linux --dart-define=TONTINET_SERVEUR=https://…`, par défaut le Nginx du labo).

## Mon compte (avatar en haut à droite)

Liste de réglages groupés ; chaque ligne montre sa valeur actuelle et ouvre sa page.

- **Compte** : Mon profil (prénom, nom, téléphone), E-mail (identifiant, modifiable seulement par l'organisatrice), Changer mon mot de passe.
- **Affichage** : Thème (automatique, clair, sombre), Taille du texte (avec aperçu), Texte en gras.
- **Aide** : Signaler un conflit (pastille rouge = fiches en conflit), Mes signalements.
- **Synchronisation** : connecté / hors ligne, Envoyer maintenant.
- **Se déconnecter** (en bas, en rouge), avec confirmation.

## Couleurs

Une seule couleur d'action (bleu ardoise, doux) ; trois couleurs d'état désaturées, avec le même sens partout :
vert = fait (payé, envoyé), orange = en attente, rouge = problème (hors ligne, conflit, refus).
En thème sombre, ces quatre couleurs ont des variantes un peu plus lumineuses (`Couleurs.primaireSombre`…),
lues avec `context.primaire`, `context.succes`, etc. Le reste est en gris neutre ; pas de bordures, les cartes blanches se détachent du fond gris (`lib/theme.dart`).

## Fiches des membres et tontines

- **Tontine pas encore lancée** : le premier onglet devient « Inscriptions » (places
  restantes, liste des inscrits). « Inscrire un participant » ouvre un parcours en 3 étapes :
  1. **Identité** : prénom, nom, âge (18 ans au moins), téléphone, NPI (10 chiffres), quartier, profession ;
  2. **Règlement intérieur** (`lib/reglement.dart`) : à faire défiler jusqu'au bout avant de cocher « lu et accepté » ;
  3. **Signature** sur une feuille blanche (`lib/ecrans/signature.dart`), exportée en PNG.

  La fiche puis le règlement signé (version, empreinte SHA-256 du texte, signature) sont gardés
  sur le téléphone et envoyés dans cet ordre (`PUT /membres`, puis `PUT /engagements/{id}`).
- **Membres** : le collecteur consulte et corrige le nom, le prénom, l'âge et le numéro.
  Le numéro n'est jamais affiché en entier (RG7) : il saisit un nouveau numéro, ou laisse
  vide pour garder l'actuel. Les inscriptions ne sont possibles qu'avant le lancement.
- Chaque modification est gardée sur le téléphone (table `modification`) avec le
  **contexte** (version vectorielle) de la fiche lue, puis envoyée après les cotisations.
  Renvoi = même version = `doublon`. Si un autre collecteur a modifié la même fiche hors
  connexion, le serveur garde les deux versions et la fiche est marquée « en conflit » :
  l'organisatrice tranche.
- **Tontines** : chaque tontine chargée reste en cache ; on passe de l'une à l'autre
  sans réseau (onglet Tontines, ou en touchant le nom de la tontine en haut).

## Fonctionnement

1. **Enregistrer** écrit la cotisation dans la base locale (état « en attente »), puis
   demande une synchronisation. Rien n'est perdu si le réseau est coupé.
2. Le synchroniseur envoie les cotisations en attente dans l'ordre de saisie :
   - `200` → « synchronisée » (avec « renvoi reconnu » si le serveur répond `doublon: true`) ;
   - `404`, `409`, `422` (membre inconnu, tour déjà versé, montant faux…) → « rejetée » avec le motif ; on passe à la suivante ;
   - réseau coupé, délai dépassé, `5xx` ou toute autre réponse inattendue (400 d'un portail Wi-Fi…)
     → arrêt, la cotisation reste en attente ; nouvel essai dans 2 s, puis 4, 8… 64 s.
3. Au retour au premier plan et au démarrage, l'application resynchronise.
4. La liste des membres et le montant sont gardés en cache : il faut du réseau
   **une seule fois** (bouton « Charger ») pour pouvoir saisir ensuite hors connexion.

Toutes les requêtes sont en **HTTPS** et l'application n'accepte que les certificats
signés par l'AC du projet (`assets/ca.crt`, copiée par `../tls/generer_certificats.sh`) : RG7 en transit.

## Lancer

Prérequis : Flutter 3.50 (ici dans `~/development/flutter` :
`export PATH="$HOME/development/flutter/bin:$PATH"`) ; sous Linux, `sudo apt install libsecret-1-dev`.
Le service doit tourner, avec des données : depuis `code/`,
`docker compose up -d --build && python3 scripts/demo_j2.py`.

```bash
flutter pub get
flutter run -d linux        # version bureau → https://localhost:8443
flutter run                 # émulateur Android → https://10.0.2.2:8443
```

Comptes de démonstration (après `demo_j2.py`) : collecteur `koffi@gmail.com` / `koffi-provisoire`
(à changer à la première connexion) ; membre : téléphone `+2290197000000`, NPI `2026000000`.

Sur un vrai téléphone, mettre dans ⚙ Paramètres l'adresse IP du PC
(il faut alors l'ajouter aux noms du certificat dans `../tls/generer_certificats.sh`).

## Tests

```bash
flutter test                                   # tous les tests rapides (serveur simulé)
TONTINET_SERVEUR=https://localhost:8443 flutter test test/integration_serveur_test.dart   # vraie grappe
flutter test integration_test/portail_membre_test.dart -d linux                         # vraie application
```

Détail dans [`test/`](test/README.md) et [`integration_test/`](integration_test/README.md) ;
le tableau des essais du TP6 est dans `REPONSES.md`.
