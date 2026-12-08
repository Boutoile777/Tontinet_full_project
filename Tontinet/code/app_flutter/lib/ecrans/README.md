# app_flutter/lib/ecrans/ — les écrans

Les écrans lisent l'état préparé par `../collecte.dart` (collecteur) ou `../membre.dart`
(membre) ; ils n'appellent jamais le réseau eux-mêmes.

**Espace collecteur**

| Fichier | Écran |
|---|---|
| `connexion.dart` | connexion (e-mail + mot de passe), mot de passe oublié, changement du mot de passe provisoire |
| `accueil.dart` | tour en cours (carte verte : progression, bénéficiaire), membres « à encaisser » / « ont payé », saisie en 2 gestes, reçu |
| `inscription.dart` | inscription d'un membre en 3 étapes : identité, règlement, signature |
| `signature.dart` | feuille blanche où le membre signe avec le doigt (exportée en PNG) |
| `membres.dart` | participants : consulter et corriger une fiche, même hors connexion (numéros masqués) |
| `tontines.dart` | tontines confiées au collecteur : passer de l'une à l'autre (cache) |
| `journal.dart` | file d'envoi : en attente, refusées (motif), envoyées ; « Envoyer maintenant » |
| `parametres.dart` | mon compte : profil, affichage (thème, taille du texte, gras), signaler un conflit, déconnexion |

**Espace membre**

| Fichier | Écran |
|---|---|
| `portail_membre.dart` | choix « Je suis membre / collecteur », connexion et activation du membre |
| `espace_membre.dart` | les quatre onglets du membre : Accueil, Mes tours, Notifications, Profil |

**Commun** : `communs.dart` (bandeau réseau, carte verte du tour, barre de progression, étiquettes d'état, pastilles d'icône, encarts d'information). Le logo (carré vert « T » + TontiNet) est dans `connexion.dart`.
