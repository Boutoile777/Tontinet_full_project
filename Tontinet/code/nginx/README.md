# nginx/ — le point d'entrée HTTPS

`nginx.conf` configure le conteneur `nginx`, seule adresse que connaissent l'application
et le navigateur : **https://localhost:8443** (le port 8080 redirige vers 8443).

| Chemin | Vers | Rôle |
|---|---|---|
| `/` (API) | r1, r2, r3 en HTTPS | répartit les requêtes ; une réplique qui ne répond pas est écartée 5 s et la requête passe à la suivante |
| `/tableau/` | fichiers de l'image | le tableau de bord de l'organisatrice (construit par `../tableau_de_bord/Dockerfile`) |
| `/mqtt` | Mosquitto, port 8884 (WebSocket TLS) | flux en direct du tableau de bord |
| `/repliques/r1/etat` (r2, r3) | chaque réplique | rôle Raft et terme de chacune, même si une autre est arrêtée |

Points importants :

- Nginx vérifie le certificat des répliques (`proxy_ssl_verify`, AC du projet) : tout reste
  chiffré jusqu'au serveur (RG7).
- Il ne rejoue sur une autre réplique que les méthodes **idempotentes** (GET, PUT), jamais
  un POST : c'est sans danger parce que chaque cotisation a son identifiant.
- Le DNS interne de Docker est relu toutes les 5 s : Nginx démarre même si une réplique est arrêtée.

L'image est construite à partir de `../tableau_de_bord/` (elle contient la page) ;
ce fichier est monté par `docker-compose.yml`. Après une modification :
`docker compose restart nginx`.

Arrêter Nginx (`docker compose stop nginx`) simule le **mode avion** de l'application :
elle ne joint plus le service, mais les répliques continuent entre elles.
