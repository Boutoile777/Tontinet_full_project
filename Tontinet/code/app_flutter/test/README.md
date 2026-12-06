# app_flutter/test/ — tests de l'application

```bash
flutter test                  # tout, avec un serveur simulé (aucune grappe nécessaire)
```

| Fichier | Ce qui est vérifié |
|---|---|
| `synchro_test.dart` | base locale, client REST, synchroniseur (TP6) : essais (a) mode avion, (b) serveur coupé pendant l'envoi, (c) application tuée avant la mise à jour locale ; recul 2 → 64 s ; refus 409/422 |
| `ecran_test.dart` | écrans du collecteur, réseau coupé (exactement le mode avion) : saisie, bandeau « en attente », journal, inscription |
| `portail_membre_test.dart` | portail membre : choix de l'espace, activation, tontines, notifications MQTT simulées et dédupliquées |
| `chiffrement_test.dart` | RG7 : aucun nom, numéro ni NPI lisible dans le fichier de la base |
| `reglement_test.dart` | texte du règlement et son empreinte |
| `integration_serveur_test.dart` | bout en bout contre la **vraie grappe Docker** en HTTPS (lancé seulement si `TONTINET_SERVEUR` est donné) |

```bash
# après `docker compose up -d && python3 scripts/demo_j2.py` (depuis code/)
TONTINET_SERVEUR=https://localhost:8443 flutter test test/integration_serveur_test.dart
```
