# serveur/proto/ — contrat gRPC entre répliques

`tontinet.proto` décrit les deux services que les répliques s'appellent entre elles
(port 50051, TLS mutuel) :

| Service | Appel | Rôle |
|---|---|---|
| `Replication` | `Fusionner(EtatCrdt) → EtatCrdt` | anti-entropie : j'envoie mon état, tu le fusionnes et tu renvoies le tien |
| `Raft` | `DemanderVote` | pré-vote et vote d'une élection |
| `Raft` | `AjouterEntrees` | réplication du journal et battements du leader |
| `Raft` | `Soumettre` | un suiveur relaie au leader une commande reçue d'un client |

Les souches Python sont générées dans `../tontinet/pb/` par `../generer.sh` (à relancer
après chaque modification du contrat ; le `Dockerfile` le fait à chaque construction).
