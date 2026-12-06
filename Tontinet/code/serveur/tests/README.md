# serveur/tests/ — tests du serveur

```bash
cd code/serveur && ./generer.sh && ../.venv/bin/python -m pytest -q
```

Pas besoin de Docker : `test_grappe.py` lance trois vraies répliques sur localhost, qui
se parlent en gRPC, avec un prestataire et un courtier MQTT simulés.

| Fichier | Ce qui est vérifié |
|---|---|
| `test_domaine.py` | G-Set (commutatif, associatif, idempotent), machine à états (versement unique, compensation), règles métier (montant fixe, fréquences, plafond), relecture d'une ancienne base |
| `test_horloges.py` | versions vectorielles (figure 3.3 du cours), registre multi-valeurs : conflit puis règlement, remplacement causal, écriture périmée, persistance du conflit |
| `test_grappe.py` | un seul leader ; convergence après une panne et après la panne du leader ; 503 sans majorité ; versement unique et compensation ; partitions (suiveur isolé, leader isolé) ; TLS mutuel et refus d'un client gRPC en clair |
| `test_auth.py` | TP7 : empreintes scrypt, jetons, révocation, droits par tontine, mot de passe provisoire, plafond, 429 |
| `test_membre.py` | portail membre : activation, lecture seule, comptes MQTT limités, notifications « c'est votre tour » et « fiche modifiée » |
| `test_tableau_de_bord.py` | connexion de l'organisatrice (jeton valable sur les 3 répliques, révoqué si le mot de passe change, 429), accès MQTT réservé |
| `test_prestataire.py` | un prestataire qui redémarre après un virement ne paie pas une seconde fois |
