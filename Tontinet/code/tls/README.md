# tls/ — certificats du projet (RG7 en transit)

Tous les échanges de TontiNet sont chiffrés :

| Échange | Protocole | Port |
|---|---|---|
| application, navigateur → Nginx | HTTPS (TLS 1.2/1.3) | 8443 |
| Nginx → répliques, accès direct aux répliques | HTTPS, certificat vérifié | 8001-8003 |
| réplique ↔ réplique | gRPC en **TLS mutuel** (un pair sans certificat de l'AC est refusé) | 50051, interne |
| répliques, application → Mosquitto | MQTT sur TLS, comptes obligatoires | 8883 |
| tableau de bord → Mosquitto | MQTT sur WebSocket TLS, via Nginx | 8443 `/mqtt` |
| leader → prestataire | HTTPS | 9000 |

| Fichier | Rôle |
|---|---|
| `ca.crt` | autorité de certification (AC) du projet : clients et serveurs ne font confiance qu'à elle |
| `serveur.crt`, `serveur.key` | certificat commun à tous les services (serveur **et** client, pour le TLS mutuel) |
| `generer_certificats.sh` | recrée l'AC et le certificat (valables un an) et copie `ca.crt` dans l'application |

```bash
sh tls/generer_certificats.sh       # depuis code/, puis : docker compose up -d --build
```

Noms couverts : `localhost`, `127.0.0.1`, `10.0.2.2` (la machine vue de l'émulateur Android),
`r1`, `r2`, `r3`, `tontinet`, `nginx`, `mosquitto`, `prestataire`. Pour un vrai téléphone,
ajouter l'adresse IP du PC dans `NOMS` et régénérer.

**Choix de laboratoire** : la clé privée est livrée dans le dossier pour qu'une autre équipe
lance la démonstration sans rien installer. En production, chaque serveur aurait sa propre
clé, jamais copiée, signée par une vraie AC.
