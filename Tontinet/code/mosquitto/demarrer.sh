#!/bin/sh
# Premier démarrage : crée le compte administrateur `serveur` (les répliques).
# Les répliques créent ensuite, à chaque connexion, les rôles et le compte
# `organisatrice` (commandes rejouables), puis un compte par membre activé.
set -e
F=/mosquitto/data/dynsec.json
if [ ! -f "$F" ]; then
  mosquitto_ctrl dynsec init "$F" serveur "$MQTT_MOT_DE_PASSE_SERVEUR" >/dev/null
  chown mosquitto:mosquitto "$F" 2>/dev/null || true
  chmod 600 "$F"
  echo "compte MQTT « serveur » créé"
fi
exec /docker-entrypoint.sh /usr/sbin/mosquitto -c /mosquitto/config/mosquitto.conf
