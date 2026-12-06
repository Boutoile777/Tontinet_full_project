# tableau_de_bord/ — tableau de bord web de l'organisatrice

Application web (React 19, TypeScript, Tailwind CSS 4, Vite) servie par Nginx sur
**https://localhost:8443/tableau/**. Une seule organisatrice pour tout le projet : on se
connecte avec son mot de passe (`Organisatrice-2026` au laboratoire, variable
`MOT_DE_PASSE_ORGANISATRICE`).

## Ce qu'on y fait

- **Vue d'ensemble** : chiffres clés (tontines en cours, encaissé, versé, aujourd'hui, à
  traiter), montants encaissés par jour, avancement des tontines, **fil en direct** des événements.
- **Tontines** : filtrer par phase, **créer une tontine** (montant libre, 8 fréquences,
  aperçu de la cagnotte), la lancer (ordre choisi ou tirage au sort), suivre chaque tour :
  qui a payé, collecte par tour, encaissé par collecteur, membres.
- **Fiche d'un membre** : identité (numéros masqués), tours payés ou manquants, règlement signé,
  reçus ; trancher un conflit de fiche.
- **Collecteurs** : créer un compte, **modifier** son nom et ses tontines, lui donner un mot de
  passe provisoire ; **fiche du collecteur** (encaissé, activité, membres suivis, dernières saisies).
- **À traiter** : conflits de fiches, signalements des collecteurs, mots de passe oubliés.
- **Grappe** : rôle Raft et terme de r1, r2, r3, même quand l'une est arrêtée.
- Thème clair ou sombre.

## Comment ça marche

| Échange | Protocole | Détail |
|---|---|---|
| page → API | REST sur HTTPS (Nginx) | mêmes routes que `scripts/organisatrice.py` ; même adresse que la page, donc pas de CORS |
| connexion | `POST /organisatrice/connexion` | jeton signé de 8 h, gardé dans l'onglet (`sessionStorage`) ; un 401 ramène à la connexion |
| temps réel | MQTT sur WebSocket (`wss://…:8443/mqtt`) | identifiants donnés par `GET /organisatrice/mqtt` après la connexion, jamais dans le code ; chaque événement recharge les chiffres et s'affiche dans le fil |
| état des répliques | `GET /repliques/rX/etat` | Nginx interroge chaque réplique |

Tout est aussi rechargé toutes les 20 s : un message MQTT perdu ne laisse pas de chiffre faux.
Une cotisation n'est comptée qu'une fois par membre et par tour, comme sur le serveur
(`src/calculs.ts`).

## Lancer

**Utiliser** : rien à installer. `docker compose up -d --build` (depuis `code/`) construit la
page dans l'image Nginx (`Dockerfile` : Node construit `dist/`, Nginx la sert).

**Développer** (Node.js 22) :

```bash
npm install
npm run dev          # http://localhost:5173/tableau/ ; Vite relaie l'API et le flux vers https://localhost:8443
npm test             # tests des calculs (vitest)
npm run verifier     # contrôle des types TypeScript
npm run build        # construit dist/
```

Après une modification : `docker compose up -d --build nginx` pour la mettre en ligne.

## Contenu

| Élément | Rôle |
|---|---|
| [`src/`](src/README.md) | le code de la page |
| `index.html` | page d'entrée (applique le thème avant l'affichage) |
| `vite.config.ts` | base `/tableau/`, relais de développement vers Nginx |
| `Dockerfile` | image Nginx avec la page construite |
| `package.json` | dépendances et commandes |
| `dist/`, `node_modules/` | générés (construction, dépendances) |
