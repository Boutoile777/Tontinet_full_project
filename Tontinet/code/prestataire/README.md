# prestataire/ — prestataire de paiement simulé

Le système externe qui exécute le versement de la cagnotte (RG5). Il n'est appelé que par
le **leader** TontiNet, pendant la saga du versement. Petite API FastAPI en HTTPS, port 9000.

Il tient une **caisse** par tontine et un **portefeuille** par membre.

| Route | Rôle |
|---|---|
| `PUT /depots/{cle}` | dépôt des espèces collectées sur la caisse de la tontine (simulé) |
| `PUT /virements/{cle}` | virement de la caisse vers le portefeuille du bénéficiaire |
| `GET /caisses/{tontine}`, `GET /portefeuilles/{membre}` | soldes (pour vérifier une démonstration) |
| `GET /journal` | toutes les opérations effectuées |
| `PUT /portefeuilles/{membre}/blocage` | bloquer un portefeuille, pour tester la compensation de la saga |

**Idempotence** : chaque écriture porte une clé (`{tontine}-{tour}-depot`,
`{tontine}-{tour}-virement`). Rejouer une clé renvoie le résultat déjà obtenu, sans
débiter deux fois. Seuls les succès sont mémorisés : un refus peut être retenté.

**Durable** : avec `PRESTATAIRE_ETAT` (fichier), tout l'état, clés comprises, est écrit
**avant** chaque réponse. Un redémarrage au milieu d'un versement ne fait donc pas payer
deux fois (vérifié par `serveur/tests/test_prestataire.py`).

```bash
curl -s --cacert ../tls/ca.crt https://localhost:9000/journal     # depuis code/prestataire
```
