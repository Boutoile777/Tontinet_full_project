# scripts/ — démonstrations et outil de l'organisatrice

Quatre scripts Python, à lancer depuis `code/` une fois le service démarré
(`docker compose up -d --build`). Ils passent tous en HTTPS et vérifient les
certificats avec `tls/ca.crt`.

| Script | Rôle | Dépendances |
|---|---|---|
| `preparer.py` | données de départ propres : 1 tontine, 1 collecteur, 10 membres inscrits avec règlement signé, aucune cotisation | bibliothèque standard |
| `demo_j2.py` | démonstration du jalon J2 : convergence des 3 répliques après une panne | bibliothèque standard |
| `demo_j4.py` | démonstration du jalon J4 : panne simulée **avec la vraie application** | bibliothèque standard ; `paho-mqtt` pour afficher les notifications |
| `organisatrice.py` | l'organisatrice en ligne de commande (tontines, collecteurs, conflits, tableau en direct) | bibliothèque standard |

⚠ `preparer.py`, `demo_j2.py` et `demo_j4.py` **remettent les données à zéro** (`docker compose down -v`)
avant de commencer (`demo_j2.py --garder` l'évite).

## demo_j2.py — convergence (3 minutes)

```bash
python3 scripts/demo_j2.py                 # tout d'un coup (~1 min)
python3 scripts/demo_j2.py --pas-a-pas     # attend Entrée entre les étapes
python3 scripts/demo_j2.py --leader        # + panne du leader
python3 scripts/demo_j2.py --conflit       # + deux modifications concurrentes d'une fiche
```

| Étape | Ce qui est montré | Notion du cours |
|---|---|---|
| 0 | 3 répliques, 1 leader élu | Raft |
| Jours 1-2 | création envoyée à un suiveur, relayée au leader ; inscriptions sur r1 et r2 ; lancement | CP |
| Jour 3 | cotisations sur **deux répliques**, une renvoyée → `doublon: true` | G-Set, idempotence |
| Jour 4 | cotisation gardée hors connexion, envoyée plus tard via Nginx | RG2 |
| Jour 5 | **arrêt de r3**, la collecte continue ; **relance**, r3 rattrape, soldes identiques | anti-entropie |
| Bonus | arrêt du leader → nouvelle élection ; l'ancien revient comme suiveur | Raft |
| Bonus | conflit de fiche, réglé par l'organisatrice | horloges vectorielles |
| Fin | 10ᵉ cotisation → versement automatique, **un seul virement** | saga, RG5 |

À la fin, la tontine « Femmes de Zogbo » est au tour 2 : de quoi essayer l'application
et le tableau de bord (comptes dans le README principal).

## demo_j4.py — démonstration avec panne simulée

```bash
.venv/bin/python scripts/demo_j4.py          # soutenance : avec l'application
.venv/bin/python scripts/demo_j4.py --auto   # sans l'application : le script joue aussi Koffi
```

Le script prépare la tontine, crée deux collecteurs (Koffi dans l'application, Yao joué
par le script) et active le compte membre d'Awa, dont il affiche les notifications MQTT
(reçues avec **son** compte, donc exactement ce que reçoit son téléphone). Il provoque les
pannes avec `docker compose`, dit au présentateur quoi faire dans l'application (lignes
`▶`) et attend que chaque saisie arrive au serveur avant de continuer.

Avant de lancer : ouvrir le tableau de bord (<https://localhost:8443/tableau/>) et
l'application, déconnectée d'une éventuelle ancienne session.
Koffi se connecte avec `koffi@gmail.com` / `Koffi-Zogbo-2026`.

| Étape | Ce qui se passe | Ce qu'on vérifie |
|---|---|---|
| 1 | grappe, tableau de bord, application ouverts | un leader, trois répliques |
| 2 | **en ligne** : Koffi encaisse Rachida et Awa dans l'application | mêmes soldes sur r1, r2, r3 ; Awa reçoit « cotisation enregistrée » |
| 3 | Yao encaisse sur r2 puis r3 ; une réponse se perd, il renvoie | le renvoi répond `doublon`, non recompté |
| 4 | **mode avion** (Nginx arrêté) : Koffi saisit 3 cotisations | l'application affiche « 3 en attente » ; le serveur ne les a pas |
| 5 | **panne du leader** pendant la collecte | nouvelle élection ; Yao continue sur une réplique survivante |
| 6 | le réseau revient | la file de l'application part seule ; 2 répliques sur 3 suffisent |
| 7 | relance de l'ancien leader | il rattrape le solde et redevient suiveur |
| 8 | dernières cotisations → tour complet | versement automatique ; Awa reçoit « Rachida a reçu la cagnotte » puis « C'est votre tour ! » |
| Bilan | — | 10 cotisations, aucun doublon, mêmes soldes partout, **un seul virement**, tour courant 2 |

Le bilan coche chaque point (✓ ou ✗). À la fin, Awa peut ouvrir le portail membre de
l'application (`+2290197000001` / `Awa-Zogbo-2026`) pour voir ses notifications.

## organisatrice.py — l'organisatrice en ligne de commande

Même rôle que le tableau de bord web, dans le terminal (clé `CLE_ORGANISATRICE`).

```bash
python3 scripts/organisatrice.py tableau femmes-zogbo --suivre     # tableau de bord en direct
python3 scripts/organisatrice.py tontines
python3 scripts/organisatrice.py creer-tontine quartier-ahouansori --nom "Quartier Ahouansori" \
        --montant 1000 --membres 12 --frequence MENSUELLE
python3 scripts/organisatrice.py creer-collecteur yao@example.com --nom "Yao Mensah" \
        --tontines femmes-zogbo --mot-de-passe provisoire-1
python3 scripts/organisatrice.py reinitialiser yao@example.com --mot-de-passe provisoire-2
python3 scripts/organisatrice.py lancer quartier-ahouansori          # sans --ordre : tirage au sort
python3 scripts/organisatrice.py conflits femmes-zogbo
python3 scripts/organisatrice.py trancher femmes-zogbo awa --garder 1
python3 scripts/organisatrice.py signalements femmes-zogbo
python3 scripts/organisatrice.py --help
```

Variables : `TONTINET_SERVEUR` (par défaut https://localhost:8443), `CLE_ORGANISATRICE`.
