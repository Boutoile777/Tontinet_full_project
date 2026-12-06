/// État de l'application du collecteur, partagé par les écrans.
///
/// Il assemble la base locale, le client REST et le synchroniseur, et calcule
/// ce que l'écran affiche : qui a payé ce tour, combien est collecté, ce qui
/// attend d'être envoyé.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'coffre.dart';
import 'modeles.dart';
import 'reglement.dart';
import 'stockage.dart';
import 'synchro.dart';

/// Ce que montre le bandeau en haut de l'écran.
enum EtatReseau {
  /// Tout ce qui a été saisi est arrivé au serveur.
  aJour,

  /// Des cotisations attendent, pas encore d'essai (ou essai en cours).
  envoi,

  /// Le dernier essai a échoué : nouvel essai programmé.
  horsLigne,
}

/// Adresse du service, fixée à la construction de l'application et non par le
/// collecteur : `flutter build … --dart-define=TONTINET_SERVEUR=https://…`.
/// Par défaut : Nginx du labo (l'émulateur Android voit la machine hôte en 10.0.2.2).
String adresseDuService() {
  const definie = String.fromEnvironment('TONTINET_SERVEUR');
  if (definie.isNotEmpty) return definie;
  return Platform.isAndroid
      ? 'https://10.0.2.2:8443'
      : 'https://localhost:8443';
}

/// Préférences d'affichage du collecteur.
enum ModeTheme { systeme, clair, sombre }

const taillesTexte = {'Normal': 1.0, 'Grand': 1.15, 'Très grand': 1.3};

class Collecte extends ChangeNotifier {
  Collecte(this.stockage, this.certificatAc, {Coffre? coffre, this.client})
    : coffre = coffre ?? const CoffreSecurise();

  final Stockage stockage;
  final List<int> certificatAc;

  /// Jetons de session : stockage sécurisé du système, jamais SQLite (TP7).
  final Coffre coffre;

  /// Client HTTP imposé (tests) ; sinon HTTPS avec l'AC du projet.
  final http.Client? client;

  /// Une session existe sur ce téléphone (jeton de rafraîchissement gardé).
  /// Elle reste valable hors ligne : on ne redemande pas le mot de passe à
  /// chaque ouverture, seulement quand le serveur la refuse.
  bool connecte = false;

  /// Mot de passe provisoire (donné par l'organisatrice) : à changer d'abord.
  bool doitChanger = false;

  late Api api;
  Synchroniseur? synchro;

  /// Identifiant du collecteur, celui de la session (attribué par l'organisatrice).
  String collecteur = '';
  String tontineId = 'femmes-zogbo';

  // Profil (affiché dans l'application) et préférences.
  String profilPrenom = '';
  String profilNom = '';
  String profilTelephone = '';
  ModeTheme modeTheme = ModeTheme.systeme;
  double tailleTexte = 1.0;
  bool texteGras = false;
  List<Signalement> signalements = [];

  /// Revenir au choix de l'espace (membre / collecteur), depuis la connexion.
  VoidCallback? changerEspace;

  /// Membres de la tontine courante qui ont signé sur ce téléphone.
  Set<String> signesLocaux = {};

  /// Nom affiché du collecteur.
  String get nomCollecteur {
    final n = '$profilPrenom $profilNom'.trim();
    return n.isEmpty ? collecteur : n;
  }

  Map<String, Object?>? tontine;
  int tour = 1;

  /// Dernier état du tour connu du serveur (gardé en cache pour le hors connexion).
  Map<String, Object?>? etatServeur;
  DateTime? etatServeurLe;

  List<Cotisation> cotisations = [];
  List<ModificationFiche> modifications = [];
  int enAttente = 0;

  /// Tontines dont le collecteur a la charge (copies en cache).
  List<Map<String, Object?>> mesTontines = [];
  String? erreur;
  bool pret = false;
  bool chargement = false;
  Timer? _horloge;

  // ------------------------------------------------------------ cycle de vie
  Future<void> demarrer() async {
    collecteur = await stockage.lire('collecteur') ?? collecteur;
    tontineId = await stockage.lire('tontine_id') ?? tontineId;
    profilPrenom = await stockage.lire('profil_prenom') ?? '';
    profilNom = await stockage.lire('profil_nom') ?? '';
    profilTelephone = await stockage.lire('profil_telephone') ?? '';
    modeTheme = ModeTheme.values.byName(
      await stockage.lire('theme') ?? 'systeme',
    );
    tailleTexte =
        double.tryParse(await stockage.lire('taille_texte') ?? '') ?? 1.0;
    texteGras = await stockage.lire('texte_gras') == 'oui';
    _brancher(adresseDuService());
    api.acces = await coffre.lire('acces');
    api.rafraichissement = await coffre.lire('rafraichissement');
    connecte = api.rafraichissement != null && collecteur.isNotEmpty;
    doitChanger = await coffre.lire('doit_changer') == 'oui';
    tontine = await stockage.tontine(tontineId);
    tour = (tontine?['tour_courant'] as int?) ?? 1;
    await _lireEtatEnCache();
    await recharger();
    pret = true;
    notifyListeners();
    // Le compte à rebours du prochain essai se met à jour chaque seconde.
    _horloge = Timer.periodic(const Duration(seconds: 1), (_) {
      if (synchro?.prochainEssai != null) notifyListeners();
    });
    unawaited(synchroniser()); // ce qui était en attente au dernier arrêt
  }

  void _brancher(String adresse) {
    synchro?.arreter();
    api = Api(adresse, client ?? clientHttps(certificatAc))
      ..surNouveauxJetons = _garderJetons
      ..surSessionPerdue = _sessionPerdue;
    synchro = Synchroniseur(stockage, api, surChangement: recharger);
  }

  @override
  void dispose() {
    _horloge?.cancel();
    synchro?.arreter();
    super.dispose();
  }

  Future<void> recharger() async {
    cotisations = await stockage.toutes();
    modifications = await stockage.modifications();
    signalements = await stockage.signalements();
    signesLocaux = await stockage.membresAyantSigne(tontineId);
    enAttente = await stockage.nombreEnAttente();
    mesTontines = [
      for (final id in await stockage.mesTontines())
        ?await stockage.tontine(id),
    ];
    notifyListeners();
  }

  // ------------------------------------------------------------ actions
  /// Enregistre une cotisation en espèces : d'abord sur le téléphone, puis envoi.
  Future<Cotisation> encaisser(String membre) async {
    final c = Cotisation(
      id: const Uuid().v4(), // créé ici, sur le téléphone (RG3)
      tontine: tontineId,
      tour: tour,
      membre: membre,
      montant: montant, // montant fixe de la tontine (RG1)
      collecteur: collecteur,
      creeLe: DateTime.now().toIso8601String(),
    );
    await stockage.ajouter(c);
    await recharger();
    unawaited(synchroniser());
    return c;
  }

  /// Synchronise, puis met à jour le solde du serveur si l'envoi a réussi.
  Future<BilanSynchro?> synchroniser() async {
    final s = synchro;
    if (s == null || !connecte || doitChanger) {
      return null; // sans session, rien ne part
    }
    final bilan = await s.synchroniser();
    if (bilan.interruption == null && tontine != null) {
      if (bilan.fiches > 0) await chargerTontine(silencieux: true);
      await rafraichirTour(silencieux: true);
    }
    return bilan;
  }

  /// Récupère la tontine au serveur et la met en cache. Les modifications de
  /// fiches pas encore envoyées sont réappliquées par-dessus.
  Future<bool> chargerTontine({bool silencieux = false}) async {
    chargement = !silencieux;
    if (!silencieux) erreur = null;
    notifyListeners();
    try {
      final t = await api.lireTontine(tontineId);
      for (final m in (await stockage.modificationsEnAttente()).where(
        (m) => m.tontine == tontineId,
      )) {
        _appliquer(t, m);
      }
      await stockage.garderTontine(t);
      final premierChargement = tontine == null;
      tontine = t;
      if (premierChargement || !silencieux) {
        tour = t['tour_courant'] as int? ?? 1;
      }
      await rafraichirTour(silencieux: true);
      await _lireEtatEnCache();
      await recharger();
      return true;
    } catch (e) {
      if (!silencieux) {
        erreur = 'Impossible de joindre le serveur. Réessayez quand le réseau revient.';
      }
      return false;
    } finally {
      chargement = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------ plusieurs tontines
  /// Passe à une autre tontine : tout vient du cache, ça marche hors connexion.
  Future<void> changerTontine(String id) async {
    if (id == tontineId) return;
    tontineId = id;
    await stockage.ecrire('tontine_id', id);
    tontine = await stockage.tontine(id);
    tour = (tontine?['tour_courant'] as int?) ?? 1;
    erreur = null;
    await _lireEtatEnCache();
    notifyListeners();
    unawaited(chargerTontine(silencieux: true));
  }

  /// Ajoute une tontine à la liste du collecteur (il faut du réseau une fois).
  Future<bool> ajouterTontine(String id) async {
    final precedente = tontineId;
    final precedenteFiche = tontine;
    tontineId = id;
    tontine = null;
    if (await chargerTontine()) {
      await stockage.ecrire('tontine_id', id);
      return true;
    }
    tontineId = precedente;
    tontine = precedenteFiche;
    await _lireEtatEnCache();
    notifyListeners();
    return false;
  }

  Future<void> retirerTontine(String id) async {
    await stockage.retirerTontine(id);
    if (id == tontineId) {
      final reste = await stockage.mesTontines();
      tontineId = reste.isEmpty ? tontineId : reste.first;
      tontine = reste.isEmpty ? null : await stockage.tontine(tontineId);
      await stockage.ecrire('tontine_id', tontineId);
      await _lireEtatEnCache();
    }
    await recharger();
  }

  /// Tontines connues du serveur (pour en ajouter une).
  Future<List<Map<String, Object?>>> tontinesDuServeur() =>
      api.listerTontines();

  // ------------------------------------------------------------ fiches des membres
  /// La tontine accepte-t-elle encore des inscriptions ? (avant le lancement)
  bool get inscriptionsOuvertes => tontine?['phase'] == 'CREEE';

  /// Places restantes avant que la tontine soit complète.
  int get placesRestantes => max(0, nbMembres - membres.length);

  /// Enregistre la fiche d'un membre (nouveau si [membre] est null), d'abord
  /// sur le téléphone. [telephone] null : numéro inchangé.
  Future<String?> enregistrerFiche({
    String? membre,
    required String nom,
    required String prenom,
    required int age,
    String? telephone,
    String? npi,
    String quartier = '',
    String profession = '',
  }) async {
    final t = tontine;
    if (t == null) return null;
    final inscription = membre == null;
    final id = membre ?? _nouvelIdentifiant(prenom.isEmpty ? nom : prenom);
    final actuel = membres.where((m) => m['membre'] == id).firstOrNull;
    final contexte = ((actuel?['contexte'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k as String, (v as num).toInt()),
    );
    final m = ModificationFiche(
      tontine: tontineId,
      membre: id,
      nom: nom,
      prenom: prenom,
      age: age,
      telephone: telephone,
      npi: npi,
      quartier: quartier,
      profession: profession,
      contexte: contexte,
      auteur: collecteur,
      inscription: inscription,
      creeLe: DateTime.now().toIso8601String(),
    );
    await stockage.ajouterModification(m);
    _appliquer(t, m); // l'écran montre tout de suite la nouvelle fiche
    await stockage.garderTontine(t);
    await recharger();
    unawaited(synchroniser());
    return id;
  }

  /// Inscription complète (tontine pas encore lancée) : la fiche du nouveau
  /// membre, puis le règlement qu'il a lu et signé. Les deux sont gardés sur le
  /// téléphone et envoyés dans cet ordre.
  Future<String?> inscrire({
    required String nom,
    required String prenom,
    required int age,
    required String telephone,
    required String npi,
    required String quartier,
    required String profession,
    required Reglement reglement,
    required String signaturePng,
  }) async {
    final id = await enregistrerFiche(
      nom: nom,
      prenom: prenom,
      age: age,
      telephone: telephone,
      npi: npi,
      quartier: quartier,
      profession: profession,
    );
    if (id == null) return null;
    await stockage.ajouterEngagement(
      Engagement(
        id: const Uuid().v4(),
        tontine: tontineId,
        membre: id,
        reglementVersion: reglement.version,
        reglementEmpreinte: reglement.empreinte,
        signaturePng: signaturePng,
        collecteur: collecteur,
        signeLe: DateTime.now().toIso8601String(),
      ),
    );
    await recharger();
    unawaited(synchroniser());
    return id;
  }

  /// Le membre a-t-il signé le règlement ? (connu du serveur, ou signé ici)
  bool aSigne(Map<String, Object?> m) =>
      m['signe'] == true || signesLocaux.contains(m['membre']);

  /// Membres dont la fiche a une modification pas encore envoyée.
  Set<String> get fichesEnAttente => modifications
      .where(
        (m) => m.tontine == tontineId && m.etat == EtatCotisation.enAttente,
      )
      .map((m) => m.membre)
      .toSet();

  /// Dernière modification envoyée qui a révélé un conflit, par membre.
  Set<String> get fichesEnConflit => {
    for (final m in membres)
      if (m['en_conflit'] == true) m['membre'] as String,
  };

  /// Identifiant d'un nouveau membre : prénom en minuscules sans accents + 4
  /// caractères au hasard. Il est créé une seule fois sur le téléphone et garde
  /// la même valeur à chaque renvoi (idempotence).
  String _nouvelIdentifiant(String base) {
    const accents = {
      'é': 'e',
      'è': 'e',
      'ê': 'e',
      'ë': 'e',
      'à': 'a',
      'â': 'a',
      'î': 'i',
      'ï': 'i',
      'ô': 'o',
      'ö': 'o',
      'ù': 'u',
      'û': 'u',
      'ü': 'u',
      'ç': 'c',
    };
    final slug = base
        .toLowerCase()
        .split('')
        .map((ch) => accents[ch] ?? ch)
        .join()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final r = Random.secure();
    final suffixe = List.generate(
      4,
      (_) => '0123456789abcdef'[r.nextInt(16)],
    ).join();
    return '${slug.isEmpty ? 'membre' : slug}-$suffixe';
  }

  /// Reporte une modification sur la copie locale de la tontine.
  static void _appliquer(Map<String, Object?> t, ModificationFiche m) {
    final liste = ((t['membres'] as List?) ?? [])
        .cast<Map<String, Object?>>()
        .toList();
    final nouveauContexte = {
      ...m.contexte,
      m.auteur: (m.contexte[m.auteur] ?? 0) + 1,
    };
    final i = liste.indexWhere((x) => x['membre'] == m.membre);
    final avant = i >= 0 ? liste[i] : <String, Object?>{'membre': m.membre};
    final apres = {
      ...avant,
      'nom': m.nom,
      'prenom': m.prenom,
      'age': m.age,
      if (m.telephone != null) 'telephone': masquerTelephone(m.telephone!),
      if (m.npi != null) 'npi': masquerNpi(m.npi!),
      'quartier': m.quartier,
      'profession': m.profession,
      'contexte': nouveauContexte,
    };
    if (i >= 0) {
      liste[i] = apres;
    } else {
      liste.add(apres);
    }
    t['membres'] = liste;
  }

  /// Relit l'état du tour au serveur (solde, payés, manquants).
  Future<bool> rafraichirTour({bool silencieux = false}) async {
    try {
      final e = await api.lireTour(tontineId, tour);
      await stockage.ecrire(
        _cleTour,
        jsonEncode({'etat': e, 'le': DateTime.now().toIso8601String()}),
      );
      etatServeur = e;
      etatServeurLe = DateTime.now();
      if (!silencieux) erreur = null;
      notifyListeners();
      return true;
    } catch (_) {
      if (!silencieux) {
        erreur = 'Serveur injoignable : le solde affiché est le dernier connu.';
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> changerTour(int n) async {
    if (n < 1 || n > nbTours) return;
    tour = n;
    await _lireEtatEnCache();
    notifyListeners();
    unawaited(rafraichirTour(silencieux: true));
  }

  // ------------------------------------------------------------ connexion (TP7)
  Future<void> _garderJetons(Map<String, Object?> j) async {
    await coffre.ecrire('acces', j['acces'] as String);
    await coffre.ecrire('rafraichissement', j['rafraichissement'] as String);
    doitChanger = j['doit_changer'] == true;
    await coffre.ecrire('doit_changer', doitChanger ? 'oui' : 'non');
  }

  void _sessionPerdue() {
    if (!connecte) return;
    connecte = false; // les saisies en attente restent : elles partiront après reconnexion
    notifyListeners();
  }

  /// Renvoie null si la connexion a réussi, sinon le message à afficher.
  Future<String?> seConnecter(String email, String motDePasse) async {
    try {
      final j = await api.connexion(email.trim().toLowerCase(), motDePasse);
      await _ouvrirSession(j);
      return null;
    } on ErreurConnexion catch (e) {
      return e.message;
    }
  }

  Future<void> _ouvrirSession(Map<String, Object?> j) async {
    final compte = (j['collecteur'] as Map).cast<String, Object?>();
    final id = compte['id'] as String;
    if (id != collecteur && enAttente == 0) {
      // Autre collecteur sur ce téléphone : on ne garde pas les fiches du précédent.
      for (final t in await stockage.mesTontines()) {
        await stockage.retirerTontine(t);
      }
      tontine = null;
      profilPrenom = profilNom = profilTelephone = '';
    }
    collecteur = id;
    await stockage.ecrire('collecteur', id);
    if (profilPrenom.isEmpty && profilNom.isEmpty) {
      final mots = (compte['nom'] as String? ?? '').split(' ');
      await modifierProfil(
        prenom: mots.first,
        nom: mots.skip(1).join(' '),
        telephone: profilTelephone,
      );
    }
    api.acces = j['acces'] as String?;
    api.rafraichissement = j['rafraichissement'] as String?;
    await _garderJetons(j);
    connecte = true;
    notifyListeners();
    if (!doitChanger) await _apresConnexion(compte);
  }

  /// Première tontine confiée par l'organisatrice, si aucune n'est encore suivie.
  Future<void> _apresConnexion(Map<String, Object?> compte) async {
    final confiees = (compte['tontines'] as List? ?? []).cast<String>();
    if (tontine == null && confiees.isNotEmpty) {
      await ajouterTontine(
        confiees.contains(tontineId) ? tontineId : confiees.first,
      );
    }
    await recharger();
    unawaited(synchroniser());
  }

  /// Renvoie null si le changement a réussi, sinon le message à afficher.
  Future<String?> changerMotDePasse(String ancien, String nouveau) async {
    try {
      final j = await api.changerMotDePasse(ancien, nouveau);
      api.acces = j['acces'] as String?;
      api.rafraichissement = j['rafraichissement'] as String?;
      await _garderJetons(j);
      notifyListeners();
      await _apresConnexion((j['collecteur'] as Map).cast<String, Object?>());
      return null;
    } on ErreurConnexion catch (e) {
      return e.message;
    }
  }

  /// « Mot de passe oublié » : renvoie null si la demande est partie.
  Future<String?> demanderNouveauMotDePasse(String email) async {
    try {
      await api.oubli(email.trim().toLowerCase());
      return null;
    } on ErreurConnexion catch (e) {
      return e.message;
    }
  }

  /// Ferme la session : révoquée côté serveur si possible, jetons effacés du
  /// téléphone. Les saisies pas encore envoyées restent sur le téléphone.
  Future<void> seDeconnecter() async {
    try {
      await api.deconnexion();
    } catch (_) {
      // hors ligne : les jetons sont tout de même effacés du téléphone
    }
    for (final cle in ['acces', 'rafraichissement', 'doit_changer']) {
      await coffre.effacer(cle);
    }
    api.acces = api.rafraichissement = null;
    synchro?.arreter();
    _brancher(adresseDuService());
    connecte = false;
    doitChanger = false;
    notifyListeners();
  }

  // ------------------------------------------------------------ profil et préférences

  Future<void> modifierProfil({
    required String prenom,
    required String nom,
    required String telephone,
  }) async {
    profilPrenom = prenom;
    profilNom = nom;
    profilTelephone = telephone;
    await stockage.ecrire('profil_prenom', prenom);
    await stockage.ecrire('profil_nom', nom);
    await stockage.ecrire('profil_telephone', telephone);
    notifyListeners();
  }

  Future<void> choisirTheme(ModeTheme m) async {
    modeTheme = m;
    await stockage.ecrire('theme', m.name);
    notifyListeners();
  }

  Future<void> choisirTailleTexte(double t) async {
    tailleTexte = t;
    await stockage.ecrire('taille_texte', '$t');
    notifyListeners();
  }

  Future<void> choisirTexteGras(bool g) async {
    texteGras = g;
    await stockage.ecrire('texte_gras', g ? 'oui' : 'non');
    notifyListeners();
  }

  // ------------------------------------------------------------ signalements
  /// Prévient l'organisatrice d'un problème : c'est elle qui tranche les conflits.
  Future<void> signaler({required String message, String membre = ''}) async {
    await stockage.ajouterSignalement(
      Signalement(
        id: const Uuid().v4(),
        tontine: tontineId,
        collecteur: collecteur,
        message: message,
        membre: membre,
        creeLe: DateTime.now().toIso8601String(),
      ),
    );
    await recharger();
    unawaited(synchroniser());
  }

  String get _cleTour => 'tour_${tontineId}_$tour';

  Future<void> _lireEtatEnCache() async {
    final texte = await stockage.lire(_cleTour);
    if (texte == null) {
      etatServeur = null;
      etatServeurLe = null;
      return;
    }
    final m = jsonDecode(texte) as Map<String, Object?>;
    etatServeur = m['etat'] as Map<String, Object?>;
    etatServeurLe = DateTime.tryParse(m['le'] as String? ?? '');
  }

  // ------------------------------------------------------------ vues calculées
  int get montant => tontine?['montant'] as int? ?? 0;
  String get nomTontine => tontine?['nom'] as String? ?? tontineId;

  List<Map<String, Object?>> get membres =>
      ((tontine?['membres'] as List?) ?? const []).cast<Map<String, Object?>>();

  int get nbMembres => (tontine?['nb_membres'] as int?) ?? membres.length;
  int get nbTours => (tontine?['nb_tours'] as int?) ?? nbMembres;

  String nomDe(String membre) => nomComplet(
    membres.firstWhere(
      (m) => m['membre'] == membre,
      orElse: () => {'nom': membre},
    ),
  );

  String? get beneficiaire {
    final b = etatServeur?['beneficiaire'] as String?;
    if (b != null) return b;
    final ordre = (tontine?['ordre'] as List?)?.cast<String>();
    return ordre != null && tour <= ordre.length ? ordre[tour - 1] : null;
  }

  /// Cotisations saisies sur ce téléphone pour le tour affiché (hors rejetées).
  List<Cotisation> get saisiesDuTour => cotisations
      .where(
        (c) =>
            c.tontine == tontineId &&
            c.tour == tour &&
            c.etat != EtatCotisation.rejetee,
      )
      .toList();

  /// Membres qui ont payé ce tour : connus du serveur, ou saisis ici.
  Set<String> get payes => {
    ...((etatServeur?['payes'] as List?) ?? const []).cast<String>(),
    ...saisiesDuTour.map((c) => c.membre),
  };

  /// Membres dont la cotisation de ce tour attend encore d'être envoyée.
  Set<String> get enAttenteDuTour => saisiesDuTour
      .where((c) => c.etat == EtatCotisation.enAttente)
      .map((c) => c.membre)
      .toSet();

  int get collecte => payes.length * montant;
  int get attendu => nbMembres * montant;
  bool get tourVerse => etatServeur?['etat'] == 'VERSE';

  EtatReseau get etatReseau {
    final s = synchro;
    if (s != null && s.prochainEssai != null) return EtatReseau.horsLigne;
    if (enAttente > 0) return EtatReseau.envoi;
    return EtatReseau.aJour;
  }

  int get secondesAvantEssai {
    final p = synchro?.prochainEssai;
    if (p == null) return 0;
    final s = p.difference(DateTime.now()).inSeconds;
    return s < 0 ? 0 : s;
  }
}

/// RG7 : le téléphone n'affiche jamais un numéro complet (comme le serveur).
String masquerTelephone(String numero) => numero.length <= 4
    ? '****'
    : '${'*' * (numero.length - 4)}${numero.substring(numero.length - 4)}';

/// RG7 : seuls les 3 derniers chiffres du NPI sont affichés (comme le serveur).
String masquerNpi(String npi) => npi.isEmpty
    ? ''
    : '${'*' * (npi.length > 3 ? npi.length - 3 : 0)}${npi.substring(npi.length > 3 ? npi.length - 3 : 0)}';
