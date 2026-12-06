# serveur/tontinet/ — le code d'une réplique

Un seul processus Python par réplique. `app.py` démarre, dans la même boucle asyncio :
le serveur gRPC interne (Raft et anti-entropie, port 50051), l'API REST (FastAPI, port 8000,
en HTTPS) et les tâches de fond (élection, anti-entropie, saga).

| Fichier | Rôle |
|---|---|
| `app.py` | assemblage et point d'entrée (`python -m tontinet.app`) ; configuration par variables d'environnement |
| `api.py` | API REST : tontines, membres, cotisations, tours, comptes, portail membre, tableau de bord |
| `raft.py` | Raft simplifié : pré-vote, élection, réplication du journal, validation à la majorité, relais des commandes au leader |
| `replication.py` | anti-entropie push-pull : échange périodique des G-Set avec chaque pair, et aussitôt après chaque écriture |
| `saga.py` | saga du versement (leader seul) : T1 tour « en cours de versement », T2 dépôt, T3 virement ; reprise par un nouveau leader ; notifications « bénéficiaire » et « c'est votre tour » |
| `paiement.py` | client du prestataire simulé : dépôt et virement avec clé d'idempotence |
| `notifieur.py` | publication MQTT (QoS 1) et création des comptes MQTT des membres |
| `auth.py` | mots de passe (scrypt), jetons signés HMAC, révocation par génération, limite d'essais, organisatrice |
| `stockage.py` | SQLite : éléments des CRDT, terme, vote et journal Raft, écrits avant toute réponse |
| `tls.py` | contextes TLS : HTTPS, gRPC mutuel, MQTT |
| [`domaine/`](domaine/README.md) | cœur métier, sans réseau |
| `pb/` | souches gRPC **générées** par `../generer.sh` (ne pas modifier à la main) |

## Le trajet d'une cotisation

1. `PUT /cotisations/{id}` arrive sur une réplique quelconque (`api.py`), qui vérifie le jeton
   et les droits du collecteur.
2. `domaine/registre.py` l'ajoute au G-Set (ou répond `doublon: true` si l'id est déjà connu)
   et l'écrit sur disque (`stockage.py`).
3. `replication.py` l'envoie aussitôt aux deux autres répliques ; `notifieur.py` publie la
   notification au membre et à l'organisatrice.
4. `saga.py`, sur le leader, voit que le tour est complet et lance le versement par Raft.
