# app_flutter/assets/ — fichiers embarqués dans l'application

`ca.crt` : le certificat de l'autorité de certification du projet. L'application
n'accepte **que** les serveurs signés par elle (HTTPS et MQTT, RG7), et non les AC du
système. Il est copié ici par `../../tls/generer_certificats.sh` : à chaque nouveau
certificat, reconstruire l'application.
