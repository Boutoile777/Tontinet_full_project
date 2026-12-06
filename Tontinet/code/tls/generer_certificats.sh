#!/bin/sh
# Certificats TLS du laboratoire (RG7 : données personnelles protégées en transit).
#
# Crée une autorité de certification (AC) propre au projet, puis UN certificat
# partagé par tous les services du docker-compose. Le certificat sert aussi de
# certificat client : les répliques s'authentifient mutuellement en gRPC (mTLS).
#
#   sh tls/generer_certificats.sh        (depuis le dossier code/)
#
# AU LABO SEULEMENT : la clé privée est livrée avec le dossier pour que l'autre
# équipe puisse lancer la démonstration sans rien installer. En production, chaque
# serveur aurait sa propre clé, jamais copiée, et l'AC serait une vraie AC.
set -eu
cd "$(dirname "$0")"

# Noms par lesquels les services se joignent (réseau Docker) ou sont joints depuis l'hôte.
# 10.0.2.2 : la machine hôte vue depuis l'émulateur Android.
# « tontinet » est le nom du groupe de répliques dans nginx.conf (upstream).
NOMS="DNS:localhost,IP:127.0.0.1,IP:10.0.2.2,DNS:r1,DNS:r2,DNS:r3,DNS:tontinet,DNS:nginx,DNS:mosquitto,DNS:prestataire"

openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -keyout ac.key -out ca.crt -subj "/CN=AC TontiNet (labo INF2324)" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
# (keyUsage sur l'AC : exigé par la vérification stricte de Python >= 3.13)

openssl req -newkey rsa:2048 -nodes -keyout serveur.key -out serveur.csr \
  -subj "/CN=tontinet" 2>/dev/null
printf "subjectAltName=%s\nextendedKeyUsage=serverAuth,clientAuth\nkeyUsage=digitalSignature,keyEncipherment\n" \
  "$NOMS" > ext.cnf
openssl x509 -req -in serveur.csr -CA ca.crt -CAkey ac.key -CAcreateserial \
  -days 365 -extfile ext.cnf -out serveur.crt 2>/dev/null

# La clé de l'AC ne sert plus : on la supprime pour qu'aucun autre certificat ne puisse être signé.
rm -f serveur.csr ext.cnf ca.srl ac.key
# Lisible par les utilisateurs non root des conteneurs (mosquitto, nginx) : labo seulement.
chmod 644 serveur.key
# L'application Flutter embarque l'AC pour vérifier le serveur.
[ -d ../app_flutter/assets ] && cp ca.crt ../app_flutter/assets/ca.crt
echo "Certificats créés dans $(pwd) : ca.crt, serveur.crt, serveur.key"
openssl x509 -in serveur.crt -noout -ext subjectAltName
