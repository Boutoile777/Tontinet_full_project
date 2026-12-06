/// Une cotisation saisie par le collecteur sur son téléphone.
///
/// L'identifiant est un UUID créé sur le téléphone au moment de la saisie
/// (RG3) : c'est lui qui permet au serveur de reconnaître un renvoi et de ne
/// jamais compter deux fois la même cotisation.
library;

import 'dart:convert';

enum EtatCotisation {
  /// Enregistrée sur le téléphone, pas encore acceptée par le serveur.
  enAttente('en_attente'),

  /// Acceptée par le serveur (première réception ou doublon reconnu).
  synchronisee('synchronisee'),

  /// Refusée par le serveur (membre inconnu, tour déjà versé…) : la renvoyer
  /// ne servirait à rien, le collecteur doit corriger.
  rejetee('rejetee');

  const EtatCotisation(this.code);
  final String code;

  static EtatCotisation depuisCode(String code) =>
      values.firstWhere((e) => e.code == code);
}

class Cotisation {
  Cotisation({
    required this.id,
    required this.tontine,
    required this.tour,
    required this.membre,
    required this.montant,
    required this.collecteur,
    required this.creeLe,
    this.etat = EtatCotisation.enAttente,
    this.motif,
    this.doublon = false,
    this.soldeTour,
  });

  final String id;
  final String tontine;
  final int tour;
  final String membre;
  final int montant;
  final String collecteur;

  /// Heure du téléphone : informative seulement, le serveur ne s'en sert pas pour ordonner.
  final String creeLe;

  final EtatCotisation etat;

  /// Raison du refus quand [etat] vaut [EtatCotisation.rejetee].
  final String? motif;

  /// Vrai si le serveur l'avait déjà reçue (réponse perdue puis renvoi).
  final bool doublon;

  /// Solde du tour renvoyé par le serveur au moment de l'acceptation.
  final int? soldeTour;

  /// Corps JSON du `PUT /cotisations/{id}`.
  Map<String, Object?> versJson() => {
    'tontine': tontine,
    'tour': tour,
    'membre': membre,
    'montant': montant,
    'collecteur': collecteur,
    'cree_le': creeLe,
  };

  Map<String, Object?> versLigne() => {
    'id': id,
    'tontine': tontine,
    'tour': tour,
    'membre': membre,
    'montant': montant,
    'collecteur': collecteur,
    'cree_le': creeLe,
    'etat': etat.code,
    'motif': motif,
    'doublon': doublon ? 1 : 0,
    'solde_tour': soldeTour,
  };

  factory Cotisation.depuisLigne(Map<String, Object?> l) => Cotisation(
    id: l['id'] as String,
    tontine: l['tontine'] as String,
    tour: l['tour'] as int,
    membre: l['membre'] as String,
    montant: l['montant'] as int,
    collecteur: l['collecteur'] as String,
    creeLe: l['cree_le'] as String,
    etat: EtatCotisation.depuisCode(l['etat'] as String),
    motif: l['motif'] as String?,
    doublon: (l['doublon'] as int) == 1,
    soldeTour: l['solde_tour'] as int?,
  );
}

/// Une modification (ou une inscription) de la fiche d'un membre, faite par le
/// collecteur, en attente d'envoi. Comme une cotisation, elle est d'abord
/// gardée sur le téléphone, puis envoyée par `PUT /tontines/{t}/membres/{m}`.
///
/// [contexte] est la version vectorielle de la fiche telle que le collecteur
/// l'a lue : le serveur en déduit la nouvelle version (contexte + 1 pour
/// l'auteur). Renvoyer la même requête donne la même version : doublon.
/// Si un autre collecteur a modifié la fiche en même temps, le serveur garde
/// les deux versions et signale le conflit (l'organisatrice tranche).
class ModificationFiche {
  ModificationFiche({
    this.saisie,
    required this.tontine,
    required this.membre,
    required this.nom,
    required this.prenom,
    required this.age,
    this.telephone,
    this.npi,
    this.quartier = '',
    this.profession = '',
    required this.contexte,
    required this.auteur,
    required this.inscription,
    required this.creeLe,
    this.etat = EtatCotisation.enAttente,
    this.motif,
    this.enConflit = false,
  });

  final int? saisie;
  final String tontine;
  final String membre;
  final String nom;
  final String prenom;

  /// 0 : non renseigné.
  final int age;

  /// Nouveau numéro, ou null pour garder l'actuel (que le téléphone ne connaît
  /// que masqué : RG7).
  final String? telephone;

  /// NPI à 10 chiffres, ou null pour garder l'actuel (lu seulement masqué).
  final String? npi;
  final String quartier;
  final String profession;
  final Map<String, int> contexte;
  final String auteur;

  /// Vrai pour une inscription (nouveau membre, avant le lancement).
  final bool inscription;
  final String creeLe;
  final EtatCotisation etat;
  final String? motif;
  final bool enConflit;

  Map<String, Object?> versJson() => {
    'nom': nom,
    'prenom': prenom,
    'age': age,
    if (telephone != null) 'telephone': telephone,
    if (npi != null) 'npi': npi,
    'quartier': quartier,
    'profession': profession,
    'collecteur': auteur,
    'auteur': auteur,
    'contexte': contexte,
  };

  Map<String, Object?> versLigne() => {
    'tontine': tontine,
    'membre': membre,
    'nom': nom,
    'prenom': prenom,
    'age': age,
    'telephone': telephone,
    'npi': npi,
    'quartier': quartier,
    'profession': profession,
    'contexte': _versTexte(contexte),
    'auteur': auteur,
    'inscription': inscription ? 1 : 0,
    'cree_le': creeLe,
    'etat': etat.code,
    'motif': motif,
    'en_conflit': enConflit ? 1 : 0,
  };

  factory ModificationFiche.depuisLigne(Map<String, Object?> l) =>
      ModificationFiche(
        saisie: l['saisie'] as int,
        tontine: l['tontine'] as String,
        membre: l['membre'] as String,
        nom: l['nom'] as String,
        prenom: l['prenom'] as String,
        age: l['age'] as int,
        telephone: l['telephone'] as String?,
        npi: l['npi'] as String?,
        quartier: l['quartier'] as String? ?? '',
        profession: l['profession'] as String? ?? '',
        contexte: _depuisTexte(l['contexte'] as String),
        auteur: l['auteur'] as String,
        inscription: (l['inscription'] as int) == 1,
        creeLe: l['cree_le'] as String,
        etat: EtatCotisation.depuisCode(l['etat'] as String),
        motif: l['motif'] as String?,
        enConflit: (l['en_conflit'] as int) == 1,
      );

  static String _versTexte(Map<String, int> v) => jsonEncode(v);

  static Map<String, int> _depuisTexte(String t) =>
      (jsonDecode(t) as Map<String, Object?>).map(
        (k, v) => MapEntry(k, v as int),
      );
}

/// Nom affiché d'un membre : « Prénom Nom », ou le nom seul.
String nomComplet(Map<String, Object?> m) {
  final prenom = (m['prenom'] as String?)?.trim() ?? '';
  final nom = (m['nom'] as String?)?.trim() ?? '';
  return prenom.isEmpty ? nom : '$prenom $nom';
}

/// Un problème signalé à l'organisatrice (conflit sur une fiche, erreur…).
/// Le collecteur ne tranche pas : il prévient. Gardé sur le téléphone puis
/// envoyé par `PUT /signalements/{id}` (identifiant créé ici : pas de doublon).
class Signalement {
  Signalement({
    required this.id,
    required this.tontine,
    required this.collecteur,
    required this.message,
    this.membre = '',
    required this.creeLe,
    this.etat = EtatCotisation.enAttente,
    this.motif,
  });

  final String id;
  final String tontine;
  final String collecteur;
  final String message;
  final String membre;
  final String creeLe;
  final EtatCotisation etat;
  final String? motif;

  Map<String, Object?> versJson() => {
    'tontine': tontine,
    'collecteur': collecteur,
    'message': message,
    'membre': membre,
    'cree_le': creeLe,
  };

  Map<String, Object?> versLigne() => {
    'id': id,
    ...versJson(),
    'etat': etat.code,
    'motif': motif,
  };

  factory Signalement.depuisLigne(Map<String, Object?> l) => Signalement(
    id: l['id'] as String,
    tontine: l['tontine'] as String,
    collecteur: l['collecteur'] as String,
    message: l['message'] as String,
    membre: l['membre'] as String,
    creeLe: l['cree_le'] as String,
    etat: EtatCotisation.depuisCode(l['etat'] as String),
    motif: l['motif'] as String?,
  );
}

/// Le membre a lu le règlement et l'a signé sur le téléphone, à son inscription.
/// Envoyé par `PUT /engagements/{id}` (identifiant créé ici : pas de doublon).
class Engagement {
  Engagement({
    required this.id,
    required this.tontine,
    required this.membre,
    required this.reglementVersion,
    required this.reglementEmpreinte,
    required this.signaturePng,
    required this.collecteur,
    required this.signeLe,
    this.etat = EtatCotisation.enAttente,
    this.motif,
  });

  final String id;
  final String tontine;
  final String membre;
  final String reglementVersion;

  /// SHA-256 du texte exact du règlement lu.
  final String reglementEmpreinte;

  /// Image PNG de la signature, en base64.
  final String signaturePng;
  final String collecteur;
  final String signeLe;
  final EtatCotisation etat;
  final String? motif;

  Map<String, Object?> versJson() => {
    'tontine': tontine,
    'membre': membre,
    'reglement_version': reglementVersion,
    'reglement_empreinte': reglementEmpreinte,
    'signature_png': signaturePng,
    'collecteur': collecteur,
    'signe_le': signeLe,
  };

  Map<String, Object?> versLigne() => {
    'id': id,
    ...versJson(),
    'etat': etat.code,
    'motif': motif,
  };

  factory Engagement.depuisLigne(Map<String, Object?> l) => Engagement(
    id: l['id'] as String,
    tontine: l['tontine'] as String,
    membre: l['membre'] as String,
    reglementVersion: l['reglement_version'] as String,
    reglementEmpreinte: l['reglement_empreinte'] as String,
    signaturePng: l['signature_png'] as String,
    collecteur: l['collecteur'] as String,
    signeLe: l['signe_le'] as String,
    etat: EtatCotisation.depuisCode(l['etat'] as String),
    motif: l['motif'] as String?,
  );
}
