# TP6 — Essais hors connexion (jalon J3)

Tontine « femmes-zogbo » (2 000 F par tour), service lancé par `docker compose up -d`.
Pour chaque essai : situation, résultat attendu, résultat observé.

La colonne « Observé (tests automatiques) » vient de `test/synchro_test.dart`
(serveur simulé) et de `test/integration_serveur_test.dart` (vraie grappe Docker, HTTPS).
La colonne « Observé sur l'application » vient de la vraie application Linux (fenêtre GTK,
base locale chiffrée, HTTPS vers la grappe Docker), pilotée par
`integration_test/mode_avion_test.dart` le 6 décembre 2026. Le mode avion et les pannes sont
provoqués avec `docker compose` (voir « Rejouer les essais » plus bas).

| # | Situation | Attendu | Observé (tests automatiques) | Observé sur l'application |
|---|---|---|---|---|
| a | Mode avion : saisir 3 cotisations, puis réactiver le réseau | « 3 en attente » ; au retour du réseau, les 3 partent dans l'ordre de saisie ; solde +6 000 F | Une seule tentative pendant la coupure (arrêt au premier échec), 3 en attente ; au retour, 3 envoyées dans l'ordre, solde +6 000 F (simulé et Docker) | Hors ligne (Nginx arrêté) : 3 saisies, reçus 4D1F-D4B3, 4D1C-20AB, B85B-73DC ; bandeau « 3 en attente » ; 3 lignes en attente dans la base. Au retour du réseau, envoi automatique sans toucher l'écran ; solde serveur du tour 2 : 0 → 6 000 F ; les 3 identifiants sont au serveur |
| b | Arrêter le serveur pendant une synchronisation, puis le relancer | Les cotisations déjà acceptées sont « synchronisées », les autres restent en attente ; reprise automatique (recul 2, 4, 8… 64 s) | Serveur coupé après la 1re : 1 synchronisée, 2 en attente ; à la relance, les 2 restantes partent ; 3 reçues, solde 6 000 F. Recul doublé à chaque échec puis plafonné, remis à zéro après un succès (vérifié avec des délais réduits en millisecondes) | 3 saisies hors ligne, puis répliques gelées et « Envoyer maintenant » : l'envoi reste suspendu ; Nginx tué en pleine synchronisation → 3 en attente, compte à rebours affiché. Relance → reprise automatique, 0 en attente ; solde 6 000 → 12 000 F (+6 000). La requête coupée n'avait pas atteint le serveur (journal Nginx : 499), donc aucun renvoi « doublon » |
| c | Tuer l'application juste après un envoi (avant la mise à jour locale) | Au redémarrage, la cotisation est renvoyée avec le même identifiant ; le serveur répond `doublon: true` ; elle n'est comptée qu'une fois | Réponse perdue : la cotisation reste « en attente » ; renvoi → « synchronisée (renvoi reconnu) », solde 2 000 F et non 4 000 F (simulé) ; renvoi réel à la grappe → `doublon: true` | Le serveur répond `200 {"doublon": false, "solde_tour": 14000}` ; l'application est tuée (SIGKILL) avant de lire la réponse. Au redémarrage : 1 cotisation en attente, déjà présente au serveur ; renvoi avec le même identifiant → « synchronisée », `doublon: true` ; solde 12 000 → 14 000 F (+2 000, comptée une fois) |
| d | Vérifier le solde au serveur après chaque essai | Aucune perte, aucun doublon | Solde au serveur = solde avant + 3 × 2 000 F (Docker, `GET /tontines/femmes-zogbo/tours/{n}`) | 7 saisies sur le téléphone, 7 au serveur, chacune une seule fois ; soldes successifs 0 → 6 000 → 12 000 → 14 000 F : aucune perte, aucun doublon |

## Question de l'enseignant : panne entre l'accusé et la mise à jour locale (cas c)

Le serveur a enregistré la cotisation, mais le téléphone n'a pas eu le temps de la
marquer « synchronisée ». Elle est donc encore dans la file au redémarrage et part une
seconde fois. Ce n'est pas un problème : l'identifiant a été créé sur le téléphone à la
saisie (RG3), le `PUT /cotisations/{id}` est idempotent, et le G-Set du serveur ne
garde qu'un exemplaire par identifiant. Le serveur répond `doublon: true`, l'application
marque la cotisation « synchronisée », et le solde ne bouge pas. C'est la sémantique
« au moins une fois + idempotence ».

## Rejouer les essais sur l'application

```bash
cd code && docker compose up -d && python3 scripts/demo_j2.py      # tour 2 de femmes-zogbo ouvert
cd app_flutter
D=/tmp/essai-j3
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=abd --dart-define=DOSSIER=$D
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=c1  --dart-define=DOSSIER=$D  # tuée : « échec » normal
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=c2  --dart-define=DOSSIER=$D
cat $D/constats.txt
```

L'essai utilise un collecteur témoin (`temoin.j3@example.com`), une base et un coffre à part
(dans `$D`) : il ne touche pas à la session de koffi sur ce poste. Les pannes : `docker compose
stop nginx` (mode avion), `pause r1 r2 r3` puis `kill nginx` (serveur coupé pendant l'envoi).
Pour le cas c, le vrai client HTTPS laisse passer la requête et le processus est tué dès que la
réponse du serveur arrive, avant que l'application la lise.
