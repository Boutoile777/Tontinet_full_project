# serveur/ — une réplique du service TontiNet

Ce dossier contient le code d'**une réplique**. `docker-compose.yml` en lance trois
(r1, r2, r3) à partir de la même image ; elles se parlent en gRPC et répondent aux
clients en REST (HTTPS).

Chaque réplique combine deux modes de cohérence :

| Données | Mécanisme | Cohérence | Pourquoi |
|---|---|---|---|
| cotisations, règlements signés, signalements | **G-Set** (CRDT) + anti-entropie | à terme (AP) | la collecte ne doit jamais s'arrêter, même avec une seule réplique en marche |
| fiches des membres | **registre multi-valeurs** à versions vectorielles | à terme (AP), conflits visibles | deux collecteurs peuvent modifier la même fiche hors connexion |
| tontines, lancement, tours, versements, comptes | **Raft** (leader + journal validé à la majorité) | forte (CP) | l'argent ne sort que sur décision d'une majorité |

## Lancer

Normalement par Docker, depuis `code/` : `docker compose up -d --build`
(le `Dockerfile` installe les dépendances, régénère les souches gRPC et lance `python -m tontinet.app`).

Sans Docker, pour développer :

```bash
cd code
python3 -m venv .venv && .venv/bin/pip install -r serveur/requirements.txt pytest paho-mqtt
cd serveur && ./generer.sh          # souches gRPC à partir de proto/tontinet.proto
../.venv/bin/python -m pytest -q    # 64 tests, dont une vraie grappe de 3 répliques
```

La documentation interactive de l'API (OpenAPI) est servie sur <https://localhost:8443/docs>.

## Contenu

| Élément | Rôle |
|---|---|
| [`tontinet/`](tontinet/README.md) | le code de la réplique (API, Raft, réplication, saga, comptes, notifications) |
| [`tontinet/domaine/`](tontinet/domaine/README.md) | le cœur métier, sans réseau : CRDT, horloges, machine à états |
| [`proto/`](proto/README.md) | contrat gRPC entre répliques |
| [`tests/`](tests/README.md) | tests unitaires et tests d'une vraie grappe |
| `generer.sh` | génère `tontinet/pb/` (souches gRPC) à partir du contrat |
| `requirements.txt`, `Dockerfile` | dépendances et image |

## Opérations et sémantiques d'appel

| Opération | Échange | Cohérence | Sémantique | Pourquoi on peut réessayer sans risque |
|---|---|---|---|---|
| `PUT /tontines/{t}` créer | REST → Raft | forte (CP) | au moins une fois + idempotence | même contenu → `doublon`, autre → 409 |
| `PUT /tontines/{t}/membres/{m}` inscrire ou modifier | REST, MV-Register | à terme (AP) | au moins une fois + idempotence | version = contexte + 1 pour l'auteur : même requête → même version → `doublon` |
| `PUT /engagements/{id}` règlement signé | REST, G-Set | à terme (AP) | au moins une fois + idempotence | version + SHA-256 du texte lu + signature PNG |
| `PUT /signalements/{id}` collecteur → organisatrice | REST, G-Set | à terme (AP) | au moins une fois + idempotence | UUID créé sur le téléphone |
| `PUT /tontines/{t}/lancement` | REST → Raft | forte | au moins une fois + idempotence | même ordre (ou tirage au sort) → `doublon` ; autre ordre → 409 |
| `PUT /cotisations/{id}` | REST, G-Set | à terme (AP) | au moins une fois + idempotence | UUID créé sur le téléphone (RG3) |
| `GET …/solde`, `GET …/tours/{n}`, `GET …/conflits` | REST | lecture locale | au moins une fois | lecture sans effet |
| `Fusionner` | gRPC entre répliques | — | au moins une fois | union idempotente |
| `DemanderVote`, `AjouterEntrees` | gRPC Raft | — | au moins une fois | terme + vérification d'index |
| `Soumettre` | gRPC suiveur → leader | forte | au plus une fois par relais | commandes idempotentes dans la machine à états |
| dépôt, virement | leader → prestataire | — | au moins une fois + idempotence | clés `{t}-{n}-depot`, `{t}-{n}-virement` |
| notifications | MQTT QoS 1 | — | au moins une fois | `id_evenement` stable, dédupliqué par le client |

Codes de réponse : 404 inconnu · 409 conflit avec l'état · 422 données invalides ·
403 interdit · 429 trop d'essais de connexion · **503 + `Retry-After`** : pas de majorité, réessayer.

## Comptes et droits (TP7)

- **Collecteurs** : comptes créés par l'organisatrice (`PUT /collecteurs/{email}` : tontines
  confiées + mot de passe **provisoire**), répliqués par Raft. Seule l'empreinte scrypt du mot
  de passe entre dans le journal.
- **Connexion** : `POST /connexion` → jeton d'accès (15 min) et de rafraîchissement (30 jours),
  signés HMAC-SHA256 (`SECRET_JETONS`). Avec un mot de passe provisoire, seul
  `POST /compte/mot-de-passe` est permis.
- **Révocation** : déconnexion ou nouveau mot de passe → `generation + 1` du compte, via Raft :
  tous les jetons déjà remis tombent, sur toutes les répliques.
- **Mot de passe oublié** : `POST /connexion/oubli` marque la demande ; l'organisatrice répond
  par `PUT /collecteurs/{email}/mot-de-passe`.
- **Le serveur revérifie tout** : un collecteur ne lit et n'écrit que pour ses tontines, ne saisit
  qu'en son nom ; montant plafonné à 1 000 000 F ; 5 échecs de connexion en 5 min → 429.
- **Organisatrice** : en-tête `X-Cle-Organisatrice` pour les scripts ; pour le tableau de bord,
  `POST /organisatrice/connexion` (mot de passe unique, jeton de 8 h, révoqué si le mot de passe
  change) et `GET /organisatrice/mqtt` (identifiants du flux en direct).
- **Lire ses écritures** : une réplique suiveuse qui reçoit un jeton plus récent que son état
  rattrape d'abord le journal Raft avant de juger.

## Portail membre et notifications (RG6, RG7)

- **Activation** : `POST /membres/activation` (téléphone + NPI de la fiche, mot de passe choisi),
  une seule fois ; ensuite `POST /membres/connexion`.
- **Lecture seule** : `GET /membre/moi` (ses tontines, son tour, ses cotisations, ses identifiants
  MQTT). Un jeton de membre n'ouvre que `/membre/moi`, `/compte/mot-de-passe` et `/deconnexion`.
- **Notifications** publiées par `notifieur.py` : `cotisation_enregistree`, `beneficiaire_designe`,
  `votre_tour` (message retenu), `fiche_modifiee`, et le flux `tontinet/{t}/evenements` pour
  l'organisatrice. Chaque membre a un compte MQTT qui ne peut lire que ses propres sujets.

## Données sensibles (RG7)

Téléphone et NPI ne sont jamais renvoyés en clair (`**********0001`, `*******001`) ; une
modification sans ces champs garde les valeurs actuelles. Tous les échanges sont en TLS :
HTTPS pour l'API, gRPC en **TLS mutuel** entre répliques (un pair sans certificat de l'AC est
refusé), MQTT sur TLS (voir [`../tls/`](../tls/README.md)).

## Choix de conception

- **Espèces.** Au début du versement (étape T2 de la saga), le leader dépose le total du tour
  sur la caisse de la tontine chez le prestataire : ce dépôt est simulé.
- **Le leader vérifie avant de proposer.** « Le tour est complet » dépend des G-Set, que la
  machine à états de Raft ne peut pas lire (elle doit rester déterministe). Le leader vérifie
  avant d'inscrire la commande. C'est sûr parce qu'un G-Set ne fait que grossir.
- **Horloges vectorielles par fiche** (leçon 3.1.3) : la version ne contient que les auteurs
  de cette fiche (`{"koffi": 2, "yao": 1}`). Le client renvoie le `contexte` lu ; deux versions
  concurrentes sont gardées toutes les deux (`en_conflit: true`) et l'organisatrice tranche
  avec un contexte qui succède aux deux. Aucune saisie n'est perdue en silence.
- **Pas d'horloge pour les cotisations ni pour Raft.** Une cotisation ne change jamais (union) ;
  le **terme** Raft joue le rôle d'une horloge de Lamport. L'heure du téléphone n'ordonne rien.
- **Deux cotisations du même membre pour un tour** (deux collecteurs hors connexion) : une seule
  est comptée, la même partout (plus petit identifiant) ; l'autre est dans `doublons_a_rembourser`.
- **Pré-vote (Raft §9.6)** : une réplique isolée ne provoque pas d'élection parasite à son retour
  (vérifié avec `docker network disconnect` : leader et terme inchangés).
- **Prestataire durable** : il écrit son état (clés d'idempotence comprises) avant de répondre ;
  un redémarrage au milieu d'un versement ne fait pas payer deux fois.
- **Deux serveurs en panne sur trois** : la collecte continue (AP) ; créer, lancer et verser
  renvoient 503 (CP) faute de majorité.
