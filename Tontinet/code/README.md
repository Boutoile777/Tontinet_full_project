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

Le projet a été développé et testé sous **Ubuntu** (22.04 et plus récent). Les commandes
d'installation ci-dessous sont pour Ubuntu/Debian ; pour Windows et macOS, voir la fin de
cette section.

| Pour… | Il faut | Obligatoire ? |
|---|---|---|
| le service réparti (3 répliques, Nginx, Mosquitto, prestataire) **et** le tableau de bord web | **Docker** avec le greffon `docker compose` | oui |
| les données de départ et les démonstrations (`scripts/`) | **Python 3.11 ou plus** avec `venv` | oui |
| l'application (collecteur / membre), version bureau Linux | **Flutter 3.50** + outils de compilation Linux | oui, pour l'application |
| l'application sur Android (APK, émulateur, téléphone) | **JDK 17** + **SDK Android** | non |
| modifier le tableau de bord web | **Node.js 22** | non : il est construit dans l'image Docker de Nginx |

Rien d'autre n'est à installer : FastAPI, gRPC, Mosquitto, Nginx et le prestataire tournent
dans les conteneurs, et les certificats TLS sont fournis dans `tls/`.

## Installer les dépendances (Ubuntu / Debian)

À faire **une seule fois** par machine. Chaque étape se termine par une commande de
vérification.

### 1. Outils de base

```bash
sudo apt update
sudo apt install -y git curl unzip xz-utils zip ca-certificates
```

### 2. Docker et Docker Compose

```bash
curl -fsSL https://get.docker.com | sudo sh      # script officiel de Docker (moteur + docker compose)
sudo usermod -aG docker $USER                     # utiliser docker sans sudo
```

**Fermer la session puis se reconnecter** (ou redémarrer) pour que le groupe `docker` soit
pris en compte, puis vérifier :

```bash
docker run --rm hello-world      # « Hello from Docker! »
docker compose version           # Docker Compose version v2 ou plus
```

### 3. Python 3.11 ou plus

```bash
sudo apt install -y python3 python3-venv python3-pip
python3 --version                # 3.11 ou plus
```

Sur une version d'Ubuntu plus ancienne dont le `python3` est en 3.10 ou moins, installer
`python3.11` et `python3.11-venv` (dépôt `ppa:deadsnakes/ppa`) et utiliser `python3.11` à la
place de `python3` dans les commandes de ce README.

### 4. Flutter 3.50 (application bureau Linux)

Bibliothèques nécessaires pour compiler l'application Linux (GTK, stockage sécurisé
`libsecret`, SQLite) :

```bash
sudo apt install -y clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev \
                    libstdc++-12-dev libsecret-1-dev libsqlite3-dev
```

Flutter lui-même, installé dans `~/development/flutter` :

```bash
mkdir -p ~/development
git clone --branch 3.50.2 --depth 1 https://github.com/flutter/flutter.git ~/development/flutter
echo 'export PATH="$HOME/development/flutter/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
flutter --version                # Flutter 3.50.2
flutter doctor                   # « Linux toolchain » doit être coché
```

`flutter doctor` peut signaler que l'Android toolchain manque : ce n'est pas bloquant pour la
version bureau. Si un terminal répond « La commande flutter n'a pas été trouvée », c'est que
la ligne `export PATH=…` n'est pas dans `~/.bashrc` ; ne pas installer le paquet `snap`
proposé, qui ferait une seconde installation de Flutter.

### 5. (Facultatif) Android : APK, émulateur, téléphone

Nécessaire seulement pour construire l'APK ou lancer l'application sur un émulateur.

```bash
sudo apt install -y openjdk-17-jdk
```

Télécharger les **« Command line tools only »** pour Linux sur
<https://developer.android.com/studio#command-line-tools-only>, puis :

```bash
mkdir -p ~/Android/Sdk/cmdline-tools
unzip ~/Téléchargements/commandlinetools-linux-*_latest.zip -d ~/Android/Sdk/cmdline-tools
mv ~/Android/Sdk/cmdline-tools/cmdline-tools ~/Android/Sdk/cmdline-tools/latest

cat >> ~/.bashrc <<'FIN'
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
FIN
source ~/.bashrc

sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0"
flutter doctor --android-licenses          # accepter toutes les licences (y)
flutter doctor                             # « Android toolchain » doit être coché
```

(Le dossier de téléchargement s'appelle `~/Downloads` sur un système en anglais.)

Pour un **émulateur** (il demande la virtualisation KVM et au moins 8 Go de RAM) :

```bash
sudo apt install -y qemu-kvm && sudo usermod -aG kvm $USER     # puis se reconnecter
sdkmanager "emulator" "system-images;android-36;google_apis;x86_64"
avdmanager create avd -n tontinet -k "system-images;android-36;google_apis;x86_64" -d pixel_6
flutter emulators --launch tontinet
```

Il est souvent plus simple d'utiliser un vrai téléphone : voir
« Installer l'application sur un vrai téléphone Android » plus bas.

### 6. (Facultatif) Node.js 22, pour modifier le tableau de bord

```bash
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs
node --version                   # v22 ou plus
```

### Sous Windows ou macOS

- **Docker** : installer Docker Desktop (il fournit `docker compose`).
- **Python** : 3.11 ou plus depuis <https://www.python.org/downloads/> ; sous Windows,
  remplacer `.venv/bin/python` par `.venv\Scripts\python` dans les commandes.
- **Flutter** : suivre <https://docs.flutter.dev/get-started/install> en choisissant la
  version 3.50. L'application n'a pas de version bureau Windows ou macOS : la lancer sur un
  émulateur ou un téléphone Android (`flutter run`).
- Le service et le tableau de bord fonctionnent de la même façon (Docker).

## Démarrer

Une fois les dépendances installées. Toutes les commandes se lancent depuis ce dossier
(`code/`) : copier tout le dossier `code/` sur la machine (ou cloner le dépôt), puis
`cd code`.

**1. Le service réparti** (3 répliques, Nginx et tableau de bord, Mosquitto, prestataire) :

```bash
docker compose up -d --build                               # la 1re fois : quelques minutes (téléchargement des images)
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
flutter run -d linux                # la 1re compilation prend une à deux minutes
```

`flutter run -d linux` n'utilise pas d'émulateur : l'application s'ouvre comme un
programme Linux normal, dans une fenêtre qu'on peut rétrécir au format d'un téléphone.
Sur un émulateur Android déjà lancé, utiliser `flutter run` ; il joint la machine par
`10.0.2.2`, adresse déjà présente dans le certificat. Sur un vrai téléphone, voir plus bas.
Si l'application affiche « Hors ligne », vérifier que le service tourne (`docker compose ps`).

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

## Installer l'application sur un vrai téléphone Android

Le téléphone et le PC qui fait tourner le service doivent être sur le **même réseau Wi-Fi**.
L'application joint alors le PC par son adresse IP locale, pour l'API (port 8443) comme pour
les notifications MQTT (port 8883). Toutes les commandes se lancent depuis `code/`.

**1. Trouver l'adresse IP du PC** sur le réseau local :

```bash
hostname -I            # la première adresse, par exemple 192.168.100.25
```

**2. Ajouter cette adresse au certificat.** L'application refuse un serveur dont le
certificat ne porte pas l'adresse qu'elle joint (RG7). Dans `tls/generer_certificats.sh`,
ajouter `IP:<adresse>` à la liste `NOMS` (`IP:192.168.100.25` y est déjà), puis :

```bash
sh tls/generer_certificats.sh       # nouvelle AC, copiée aussi dans app_flutter/assets/
docker compose restart              # les services relisent les certificats
curl -s --cacert tls/ca.crt https://192.168.100.25:8443/etat     # doit répondre
```

**3. Construire l'APK** (il faut le JDK 17 et le SDK Android : étape 5 de l'installation) avec cette adresse (elle est fixée à la construction, le
collecteur ne peut pas la changer) :

```bash
cd app_flutter
flutter build apk --release --dart-define=TONTINET_SERVEUR=https://192.168.100.25:8443
cd ..
# → app_flutter/build/app/outputs/flutter-apk/app-release.apk (≈ 60 Mo)
```

**4. Mettre l'APK à disposition sur le Wi-Fi**, depuis un dossier qui ne contient que lui
(pour ne rien exposer d'autre du projet) :

```bash
mkdir -p /tmp/partage_apk
cp app_flutter/build/app/outputs/flutter-apk/app-release.apk /tmp/partage_apk/tontinet.apk
python3 -m http.server 8000 --bind 0.0.0.0 --directory /tmp/partage_apk
```

**5. Sur le téléphone** : ouvrir dans le navigateur `http://192.168.100.25:8000/tontinet.apk`,
ouvrir le fichier téléchargé, autoriser l'installation depuis le navigateur (« sources
inconnues »), puis « Installer » ; si Play Protect avertit (application hors Play Store),
« Installer quand même ».

**6. Arrêter le partage** une fois l'installation faite (`Ctrl+C` dans le terminal du
serveur HTTP).

On se connecte ensuite avec les comptes de démonstration ci-dessus, en collecteur ou en membre.

À savoir :

- **Pare-feu** : si le téléphone n'ouvre pas la page ou que l'application reste « Hors
  ligne », vérifier `sudo ufw status` ; il faut les ports 8443 et 8883 (et 8000 le temps du
  téléchargement).
- **L'adresse IP change** avec le réseau (autre Wi-Fi, salle de soutenance) : reprendre
  les étapes 1 à 5.
- **Régénérer le certificat crée une nouvelle AC** : un APK construit avant ne joint plus
  le serveur (il faut le réinstaller), l'application bureau doit être reconstruite
  (`flutter run -d linux`), et le navigateur redemande d'accepter le certificat du tableau
  de bord.
- Autre méthode, par câble : activer le débogage USB sur le téléphone, le brancher, puis
  `adb install -r app_flutter/build/app/outputs/flutter-apk/app-release.apk`.

## Limites connues

- La remise réelle des espèces par le collecteur est supposée, pas vérifiée.
- Le contrôle « tontine complète » à l'inscription est local : deux répliques qui inscrivent
  en même temps le dernier membre peuvent dépasser le nombre prévu ; le lancement exige
  alors un ordre explicite.
- Le journal Raft n'est jamais compacté, et l'anti-entropie échange l'état complet :
  suffisant à l'échelle du projet, pas au-delà de quelques milliers de cotisations.
- La notification d'une cotisation est publiée par la réplique qui la reçoit : si elle
  tombe juste avant, la notification est perdue (le tableau de bord se recharge toutes les 20 s).
