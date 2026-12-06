# app_flutter/integration_test/ — essais sur la vraie application

Ces essais ouvrent la **vraie fenêtre Linux**, avec la vraie base chiffrée, et parlent en
HTTPS à la vraie grappe Docker. Ils demandent un service lancé avec des données :
`docker compose up -d && python3 scripts/demo_j2.py` (depuis `code/`).

| Fichier | Ce qui est joué |
|---|---|
| `mode_avion_test.dart` | la liste de contrôle « mode avion » (J3/J4) : 3 cotisations hors connexion, serveur coupé pendant une synchronisation, application tuée avant la fin d'un envoi, vérification du solde au serveur. Les pannes sont provoquées avec `docker compose` |
| `portail_membre_test.dart` | portail membre : activation, tontines, notification MQTT réelle (TLS, compte du membre) |

```bash
D=/tmp/essai-j3
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=abd --dart-define=DOSSIER=$D
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=c1  --dart-define=DOSSIER=$D  # tuée : « échec » normal
flutter test integration_test/mode_avion_test.dart -d linux --dart-define=PHASE=c2  --dart-define=DOSSIER=$D
cat $D/constats.txt
flutter test integration_test/portail_membre_test.dart -d linux
```

L'essai « mode avion » utilise un collecteur témoin et une base à part (dans `$D`) : il ne
touche pas à la session ouverte sur ce poste. Les constats sont reportés dans `../REPONSES.md`.
