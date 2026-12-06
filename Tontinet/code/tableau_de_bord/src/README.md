# tableau_de_bord/src/ — le code de la page

Routage par l'adresse (`#/tontine/femmes-zogbo`, `#/collecteur/koffi%40gmail.com`…), sans
bibliothèque de routage.

| Fichier | Rôle |
|---|---|
| `main.tsx` | point d'entrée React |
| `App.tsx` | page de connexion, barre latérale, routes, fenêtres partagées (fiche, conflit, création) |
| `api.ts` | appels REST : jeton, erreurs, retour à la connexion sur 401 |
| `donnees.ts` | charge tontines, cotisations, conflits, signalements, collecteurs et état de la grappe ; recharge toutes les 20 s |
| `tempsReel.ts` | client MQTT sur WebSocket : connexion, abonnements, fil des 60 derniers événements, dédupliqués par `id_evenement` |
| `calculs.ts` | calculs purs : cotisations comptées une fois, encaissé par collecteur, activité par jour, fréquences, lecture d'un montant |
| `calculs.test.ts` | tests de ces calculs (`npm test`) |
| `types.ts` | types des réponses de l'API |
| `ensemble.tsx` | vue d'ensemble et page Tontines |
| `pages.tsx` | page d'une tontine, collecteurs, « À traiter », fil en direct |
| `fiches.tsx` | fiche d'un membre (panneau latéral) et page d'un collecteur |
| `formulaires.tsx` | créer et lancer une tontine, créer ou modifier un collecteur, mot de passe provisoire, trancher un conflit |
| `graphiques.tsx` | graphiques (Recharts), couleurs lues dans le thème |
| `illustration.tsx` | dessin SVG de la page de connexion |
| `ui.tsx` | composants de base : carte, bouton, champ, fenêtre, panneau, pastille, avatar |
| `annonces.tsx` | messages de confirmation et d'erreur |
| `index.css` | couleurs des thèmes clair et sombre, animations |
