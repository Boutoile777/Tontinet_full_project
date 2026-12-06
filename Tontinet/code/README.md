# TontiNet — tontine numérique répartie

Projet du cours INF2324 *Systèmes répartis et mobiles* (IFRI–UAC, 2026-2027).

## Le but

Une **tontine** réunit des membres qui versent chacun le même montant à chaque tour ;
à chaque tour, la cagnotte entière revient à un seul membre, à tour de rôle.

TontiNet la rend numérique, dans les conditions réelles du terrain :

- les **collecteurs** encaissent les cotisations **en espèces** et les enregistrent sur
  leur téléphone, **souvent sans réseau** ;
- un **service réparti sur trois serveurs** tient les comptes, sans perdre ni compter
  deux fois une cotisation, même quand un serveur tombe ;
- quand tout le monde a payé, la cagnotte est **versée automatiquement**, une seule fois,
  au bénéficiaire du tour ;
- les **membres** suivent leur tontine et reçoivent des notifications ;
- l'**organisatrice** crée les tontines et les comptes des collecteurs et suit tout sur un
  tableau de bord web.

Le principe qui guide l'architecture :

- **la collecte reste toujours disponible** (AP) : chaque cotisation porte un identifiant
  créé sur le téléphone et entre dans un CRDT (G-Set) que les serveurs fusionnent entre eux ;
- **l'argent ne sort que sur décision d'une majorité** (CP) : création, lancement et
  versement passent par le leader Raft.

```
  Application Flutter                 Tableau de bord web (React)
  (collecteur / membre)               de l'organisatrice
          │  HTTPS                            │  HTTPS + MQTT sur WebSocket
          ▼                                   ▼
 ┌──────────────────── Nginx :8443 (point d'entrée unique) ─────────────────────┐
 │  répartit les requêtes, écarte une réplique en panne, sert le tableau de bord │
 └────────┬────────────────────────┬────────────────────────┬────────────────────┘
      r1 :8001                 r2 :8002                 r3 :8003        ← API REST (FastAPI)
   ┌──────────┐             ┌──────────┐             ┌──────────┐
   │ G-Set    │◄──────────► │ G-Set    │◄──────────► │ G-Set    │       ← anti-entropie (gRPC, TLS mutuel)
   │ Raft     │◄──────────► │ Raft ★   │◄──────────► │ Raft     │       ← élection + journal (gRPC, TLS mutuel)
   └────┬─────┘             └────┬─────┘             └────┬─────┘
        └──────── MQTT ──────────┴──► Mosquitto :8883      ★ leader : saga du versement ──► Prestataire :9000
                                      (notifications)                                      (paiement simulé)
```

## Ce qui est livré, jalon par jalon

| Jalon | Attendu | Où |
|---|---|---|
| J1 | dossier de conception | `../TontiNet — Dossier d'architecture.docx.pdf` |
| J2 | 3 répliques sous Docker Compose, démo de convergence après panne | `serveur/`, `docker-compose.yml`, `scripts/demo_j2.py` |
| J3 | application Flutter hors connexion, synchronisation sans doublon | `app_flutter/`, essais dans `app_flutter/REPONSES.md` |
| J4 | démonstration avec panne simulée, soutenance | `scripts/demo_j4.py`, [`docs/support_soutenance.pdf`](docs/support_soutenance.pdf) |
| + | comptes et jetons (TP7), portail membre et notifications, tableau de bord de l'organisatrice | `serveur/`, `app_flutter/`, `tableau_de_bord/` |

## Prérequis

| Pour… | Il faut |
|---|---|
| lancer le service et les démonstrations | **Docker** avec `docker compose`, et `python3` (3.11 ou plus) |
| les tests du serveur, les notifications dans la démo J4 | un environnement Python : voir « Tests » plus bas |
| l'application | **Flutter 3.50** ; sous Linux : `sudo apt install libsecret-1-dev` |
| modifier le tableau de bord | Node.js 22 (pas nécessaire pour l'utiliser : il est construit dans l'image Nginx) |

## Démarrer

Toutes les commandes se lancent depuis ce dossier (`code/`).

**1. Le service réparti** (3 répliques, Nginx et tableau de bord, Mosquitto, prestataire) :

```bash
docker compose up -d --build
docker compose ps                                          # r1, r2, r3 « healthy »
curl -s --cacert tls/ca.crt https://localhost:8443/etat    # rôle Raft, terme, leader
```

**2. Des données de départ** : une tontine « Femmes de Zogbo » (10 membres, 2 000 F par
semaine), un collecteur (Koffi) et dix membres inscrits, fiche complète et règlement signé ;
aucune cotisation, tontine pas encore lancée (à lancer depuis le tableau de bord) :

```bash
python3 scripts/preparer.py         # réinitialise les données ; --lancer pour lancer aussi la tontine
```

(`python3 scripts/demo_j2.py` donne à la place un tour déjà joué et versé.)

**3. Le tableau de bord de l'organisatrice** : ouvrir <https://localhost:8443/tableau/>
(mot de passe `Organisatrice-2026`). Le navigateur signale un certificat inconnu : c'est
l'autorité de certification du projet (`tls/ca.crt`), on peut l'accepter.

**4. L'application** (version bureau Linux ; elle joint https://localhost:8443) :

```bash
cd app_flutter
flutter pub get
flutter run -d linux                # ou `flutter run` sur un émulateur Android
```

**Arrêter, reprendre, remettre à zéro :**

```bash
docker compose stop                 # tout arrêter (les données restent)
docker compose start                # reprendre
docker compose down -v              # tout supprimer, données comprises
```

### Comptes de démonstration

**Après `preparer.py` ou `demo_j2.py`** (point de départ normal) :

| Qui | Où | Identifiant | Mot de passe |
|---|---|---|---|
| Organisatrice | tableau de bord, <https://localhost:8443/tableau/> | aucun : mot de passe seul | `Organisatrice-2026` |
| Collecteur Koffi Agbo | application, « Je suis collecteur » | `koffi@gmail.com` | `koffi-provisoire`, à remplacer à la 1re connexion |
| Membres | application, « Je suis membre » | téléphone + NPI (tableau ci-dessous) | choisi par le membre à l'activation |

Un membre active son compte une seule fois avec son téléphone et son NPI, puis choisit son
mot de passe ; ensuite il se connecte avec son téléphone et ce mot de passe.

| Membre | Téléphone | NPI |
|---|---|---|
| Rachida Bello | `+2290197000000` | `2026000000` |
| Awa Sanni | `+2290197000001` | `2026000001` |
| Fatou Diallo | `+2290197000002` | `2026000002` |
| Aïcha Moussa | `+2290197000003` | `2026000003` |
| Mariam Yessoufou | `+2290197000004` | `2026000004` |
| Nafi Traoré | `+2290197000005` | `2026000005` |
| Adjoa Mensah | `+2290197000006` | `2026000006` |
| Kossiwa Akakpo | `+2290197000007` | `2026000007` |
| Bintou Kone | `+2290197000008` | `2026000008` |
| Edwige Houngbo | `+2290197000009` | `2026000009` |

(Avec `demo_j2.py`, les membres ont les mêmes téléphones et NPI, mais seulement un prénom.)

**Après `demo_j4.py`** (le script a déjà changé les mots de passe) :

| Qui | Identifiant | Mot de passe |
|---|---|---|
| Organisatrice | — | `Organisatrice-2026` |
| Collecteur Koffi (Rachida à Mariam) | `koffi@gmail.com` | `Koffi-Zogbo-2026` |
| Collecteur Yao (Nafi à Edwige) | `yao@gmail.com` | `Yao-Zogbo-2026` |
| Membre Awa (compte déjà activé) | `+2290197000001` | `Awa-Zogbo-2026` |
| Autres membres | téléphone + NPI ci-dessus | choisi à l'activation |

Ce sont des valeurs de laboratoire (`docker-compose.yml`) : en production, elles viennent de
l'environnement (voir « Configuration »).

## Démonstrations

### J2 — convergence après panne (3 minutes)

```bash
python3 scripts/demo_j2.py --pas-a-pas     # attend Entrée entre les étapes
python3 scripts/demo_j2.py --leader        # ajoute la panne du leader
python3 scripts/demo_j2.py --conflit       # ajoute un conflit de fiche (horloges vectorielles)
```

Cotisations enregistrées sur deux répliques différentes, renvoi reconnu comme doublon,
collecte hors connexion rejouée, arrêt de r3 pendant la collecte, relance et soldes
identiques, versement automatique unique.

### J4 — démonstration avec panne simulée, avec la vraie application

```bash
python3 -m venv .venv && .venv/bin/pip install -r serveur/requirements.txt pytest paho-mqtt   # une seule fois
.venv/bin/python scripts/demo_j4.py           # soutenance : le script guide, on saisit dans l'appli
.venv/bin/python scripts/demo_j4.py --auto    # sans l'application : le script joue aussi le collecteur
```

Koffi encaisse dans l'application, en ligne puis en **mode avion** ; Yao encaisse sur
d'autres répliques ; le **leader tombe** pendant la collecte ; le réseau revient et la file
de l'application part seule ; la réplique arrêtée **rattrape** ; le tour se complète et la
cagnotte est **versée une fois**. Pendant ce temps, Awa reçoit ses notifications et le
tableau de bord affiche tout en direct. Le détail des étapes est dans
[`scripts/README.md`](scripts/README.md).

### Pannes à la main

```bash
docker compose stop r3         # arrêt propre d'une réplique (`kill r3` : arrêt brutal)
docker compose start r3        # relance : elle rattrape seule
docker compose stop nginx      # « mode avion » pour l'application
docker compose logs -f r1 r2 r3          # élections, réplication, étapes de la saga
```

## Tests

```bash
# Serveur (64 tests : domaine, horloges, vraie grappe de 3 répliques, TLS, comptes, portail membre)
python3 -m venv .venv && .venv/bin/pip install -r serveur/requirements.txt pytest paho-mqtt
cd serveur && ./generer.sh && ../.venv/bin/python -m pytest -q && cd ..

# Application (serveur simulé ; le dernier test parle à la vraie grappe Docker)
cd app_flutter && flutter test && cd ..

# Tableau de bord (calculs)
cd tableau_de_bord && npm install && npm test && cd ..
```

Le détail de chaque suite est dans le README du dossier concerné.

## Organisation des dossiers

Chaque dossier a son propre README qui explique ce qu'il fait et comment il marche.

| Dossier | Rôle |
|---|---|
| [`serveur/`](serveur/README.md) | une réplique du service : API REST, Raft, G-Set, anti-entropie, saga, comptes, notifications |
| [`app_flutter/`](app_flutter/README.md) | application mobile : espace collecteur (hors connexion) et espace membre |
| [`tableau_de_bord/`](tableau_de_bord/README.md) | tableau de bord web de l'organisatrice (React, TypeScript, Tailwind) |
| [`scripts/`](scripts/README.md) | démonstrations J2 et J4, outil de l'organisatrice en ligne de commande |
| [`nginx/`](nginx/README.md) | point d'entrée HTTPS : répartition, bascule en cas de panne, tableau de bord |
| [`mosquitto/`](mosquitto/README.md) | courtier MQTT des notifications, comptes et droits par sujet |
| [`prestataire/`](prestataire/README.md) | prestataire de paiement simulé (caisse, portefeuilles, virements idempotents) |
| [`tls/`](tls/README.md) | autorité de certification du projet et certificat des services |
| [`docs/`](docs/README.md) | support de soutenance (PDF et sources) |
| `docker-compose.yml` | assemble les 7 conteneurs, leurs ports et leur configuration |

## Règles du sujet

| Règle | Comment elle est tenue |
|---|---|
| RG1 montant fixe | le montant est celui de la tontine ; le serveur refuse tout autre montant |
| RG2 espèces, hors connexion | l'application enregistre dans sa base locale et envoie plus tard ; le serveur accepte sur n'importe quelle réplique |
| RG3 identifiant unique | UUID créé sur le téléphone à la saisie : `PUT /cotisations/{id}` |
| RG4 pas de double comptage | G-Set fusionné par union ; un renvoi répond `doublon: true` ; un membre n'est compté qu'une fois par tour |
| RG5 versement | saga conduite par le leader Raft, clés d'idempotence chez le prestataire : un seul virement |
| RG6 notifications | MQTT : cotisation enregistrée, bénéficiaire désigné, « c'est votre tour », fiche modifiée |
| RG7 données protégées | TLS partout (HTTPS, gRPC mutuel, MQTT), numéros et NPI masqués, base du téléphone chiffrée |

## Configuration

Variables lues par les répliques (valeurs du laboratoire dans `docker-compose.yml`) :

| Variable | Rôle |
|---|---|
| `SECRET_JETONS` | signe les jetons de connexion (commun aux trois répliques) |
| `CLE_ORGANISATRICE` | clé des scripts de l'organisatrice (en-tête `X-Cle-Organisatrice`) |
| `MOT_DE_PASSE_ORGANISATRICE` | mot de passe du tableau de bord |
| `MQTT_MOT_DE_PASSE_SERVEUR`, `MQTT_MOT_DE_PASSE_ORGANISATRICE` | comptes MQTT des répliques et du tableau de bord |
| `ELECTION_MIN`, `ELECTION_MAX`, `BATTEMENT`, `ANTI_ENTROPIE` | délais de Raft et de l'anti-entropie, en secondes |

## Lancer sur une autre machine

Copier tout le dossier `code/` : Docker et `python3` suffisent pour le service et la
démonstration J2 (les images sont construites sur place, les certificats sont fournis).
Sur un émulateur Android, l'application joint la machine par `10.0.2.2`, déjà dans le
certificat ; pour un vrai téléphone, ajouter l'adresse IP du PC dans
`tls/generer_certificats.sh` et régénérer.

## Limites connues

- La remise réelle des espèces par le collecteur est supposée, pas vérifiée.
- Le contrôle « tontine complète » à l'inscription est local : deux répliques qui inscrivent
  en même temps le dernier membre peuvent dépasser le nombre prévu ; le lancement exige
  alors un ordre explicite.
- Le journal Raft n'est jamais compacté, et l'anti-entropie échange l'état complet :
  suffisant à l'échelle du projet, pas au-delà de quelques milliers de cotisations.
- La notification d'une cotisation est publiée par la réplique qui la reçoit : si elle
  tombe juste avant, la notification est perdue (le tableau de bord se recharge toutes les 20 s).
