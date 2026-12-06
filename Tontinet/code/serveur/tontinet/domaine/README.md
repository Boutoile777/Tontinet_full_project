# serveur/tontinet/domaine/ — le cœur métier

Code **pur** : pas de réseau, pas de framework, pas de disque. Il se teste seul
(`tests/test_domaine.py`, `tests/test_horloges.py`) et se rejoue à l'identique sur
chaque réplique.

| Fichier | Rôle |
|---|---|
| `modeles.py` | `Cotisation`, `Adhesion` (fiche d'un membre) : valeurs immuables |
| `horloge.py` | versions vectorielles : comparer (avant, après, concurrentes), fusionner, incrémenter |
| `crdt.py` | **G-Set** (ensemble qui ne fait que grossir, fusion par union) et **registre multi-valeurs** (garde les versions concurrentes d'une fiche) |
| `registre.py` | côté AP : cotisations, inscriptions, engagements, signalements ; soldes, membres payés, doublons à rembourser |
| `machine.py` | côté CP : **machine à états** répliquée par Raft (tontines, lancement, tours, étapes de la saga, comptes) ; fréquences acceptées, plafond du montant |

La machine à états est **déterministe** : appliquer le même journal donne le même état
sur les trois répliques. Elle ne lit donc jamais les G-Set ; c'est le leader qui vérifie
« tour complet » avant de proposer une commande (voir `../saga.py`).
