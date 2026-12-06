# mosquitto/ — courtier MQTT des notifications (RG6)

Le conteneur `mosquitto` (image officielle `eclipse-mosquitto:2`) transporte les
notifications : les répliques publient, les membres et l'organisatrice reçoivent.

| Fichier | Rôle |
|---|---|
| `mosquitto.conf` | deux écoutes en TLS : **8883** (MQTT : répliques, application) et **8884** (WebSocket : tableau de bord, via Nginx, non publié sur l'hôte) ; pas d'accès anonyme ; module de sécurité dynamique |
| `demarrer.sh` | au premier démarrage, crée le compte administrateur `serveur` (`MQTT_MOT_DE_PASSE_SERVEUR`), puis lance Mosquitto |

## Comptes et droits

| Compte | Créé par | Peut |
|---|---|---|
| `serveur` | `demarrer.sh` | publier sur `tontinet/#`, créer les autres comptes |
| `organisatrice` | les répliques, à leur connexion | lire `tontinet/+/evenements` et `tontinet/+/signalements` |
| `membre-<téléphone>` | la réplique qui sert `GET /membre/moi` | lire **seulement** `tontinet/{t}/membres/{m}`, `…/membres/{m}/mon-tour` et `tontinet/{t}/tours/+/beneficiaire` |

Un membre ne peut donc pas lire les notifications d'un autre. Les comptes sont gardés dans
`/mosquitto/data/dynsec.json` (volume `mqtt`), avec les messages retenus.

Suivre le flux à la main :

```bash
docker compose exec mosquitto mosquitto_sub -h mosquitto -p 8883 --cafile /tls/ca.crt \
  -u organisatrice -P labo-mqtt-organisatrice -t 'tontinet/+/evenements' -v
```
