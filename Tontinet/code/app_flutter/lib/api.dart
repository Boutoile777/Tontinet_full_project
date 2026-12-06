/// Client REST du service TontiNet (TP5, question 3).
///
/// Toutes les requêtes passent en HTTPS (RG7) : le certificat du serveur doit
/// être signé par l'autorité de certification du projet (`assets/ca.crt`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'modeles.dart';

/// Délai d'attente de chaque requête (consigne du TP5).
const delaiRequete = Duration(seconds: 5);

/// Réponses du serveur TontiNet qui rejettent définitivement une cotisation.
/// 403 : la tontine n'est pas (ou plus) confiée à ce collecteur.
const codesDefinitifs = {403, 404, 409, 422};

/// Résultat d'un envoi de cotisation.
sealed class ResultatEnvoi {}

/// Le serveur a enregistré l'écriture, ou l'avait déjà (`doublon`).
class Acceptee extends ResultatEnvoi {
  Acceptee(this.corps);

  /// Réponse JSON complète du serveur.
  final Map<String, Object?> corps;
  bool get doublon => corps['doublon'] == true;
  int? get soldeTour => corps['solde_tour'] as int?;
}

/// Refus définitif : renvoyer la même requête donnerait le même refus.
/// Seuls les codes métier du serveur TontiNet en sont : 404 (membre ou tontine
/// inconnus), 409 (conflit avec l'état : tour déjà versé, identifiant réutilisé…),
/// 422 (données invalides, montant différent du montant fixe).
class Refusee extends ResultatEnvoi {
  Refusee(this.code, this.motif);
  final int code;
  final String motif;
  bool get conflit => code == 409;
}

/// Serveur injoignable : pas de réseau, délai dépassé, 5xx, ou toute autre
/// réponse inattendue (400 d'un proxy ou d'un portail Wi-Fi, 401/403, 408, 429…).
/// Dans le doute on garde la cotisation : la perdre serait pire que la renvoyer.
/// La cotisation reste en attente et sera renvoyée (même identifiant).
class Injoignable extends ResultatEnvoi {
  Injoignable(this.raison);
  final String raison;
}

/// Client HTTP qui ne fait confiance qu'à l'AC du projet.
http.Client clientHttps(List<int> certificatAc) {
  final contexte = SecurityContext(withTrustedRoots: false)
    ..setTrustedCertificatesBytes(certificatAc);
  final client = HttpClient(context: contexte)
    ..connectionTimeout = delaiRequete;
  return IOClient(client);
}

/// Refus du serveur lors de la connexion (message à montrer au collecteur).
class ErreurConnexion implements Exception {
  ErreurConnexion(this.message);
  final String message;
  @override
  String toString() => message;
}

class Api {
  Api(this.adresse, this.client);

  /// Par exemple `https://localhost:8443` (Nginx).
  final String adresse;
  final http.Client client;

  // ------------------------------------------------------------ session (TP7)
  /// Jeton d'accès (court) joint à chaque requête : `Authorization: Bearer …`.
  String? acces;

  /// Jeton de rafraîchissement (long) : sert seulement à obtenir un nouvel accès.
  String? rafraichissement;

  /// Appelé avec la réponse de `/connexion/rafraichir` pour garder les jetons.
  Future<void> Function(Map<String, Object?> jetons)? surNouveauxJetons;

  /// Appelé quand le serveur refuse la session (révoquée, expirée) : il faut se reconnecter.
  void Function()? surSessionPerdue;

  Uri _uri(String chemin) => Uri.parse('$adresse$chemin');

  Map<String, String> get _entetes => {
    'Content-Type': 'application/json',
    if (acces != null) 'Authorization': 'Bearer $acces',
  };

  /// Envoie la requête ; sur 401, renouvelle le jeton d'accès une fois et recommence.
  Future<http.Response> _avecJeton(
    Future<http.Response> Function(Map<String, String> entetes) requete,
  ) async {
    var r = await requete(_entetes).timeout(delaiRequete);
    if (r.statusCode != 401) return r;
    if (rafraichissement != null && await _rafraichir()) {
      r = await requete(_entetes).timeout(delaiRequete);
      if (r.statusCode != 401) return r;
    }
    surSessionPerdue?.call();
    return r;
  }

  Future<bool> _rafraichir() async {
    final r = await client
        .post(
          _uri('/connexion/rafraichir'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'rafraichissement': rafraichissement}),
        )
        .timeout(delaiRequete);
    if (r.statusCode != 200) return false;
    final j = jsonDecode(r.body) as Map<String, Object?>;
    acces = j['acces'] as String?;
    rafraichissement = j['rafraichissement'] as String?;
    await surNouveauxJetons?.call(j);
    return true;
  }

  /// `POST /connexion` : renvoie les jetons et le compte du collecteur.
  Future<Map<String, Object?>> connexion(String email, String motDePasse) =>
      _postPublic('/connexion', {'email': email, 'mot_de_passe': motDePasse});

  // ------------------------------------------------------------ portail membre
  /// `POST /membres/activation` : première connexion d'un membre (téléphone +
  /// NPI de sa fiche) ; il choisit son mot de passe. Renvoie les jetons.
  Future<Map<String, Object?>> activerMembre(
    String telephone,
    String npi,
    String motDePasse,
  ) => _postPublic('/membres/activation', {
    'telephone': telephone,
    'npi': npi,
    'mot_de_passe': motDePasse,
  }, messages: _messageActivation);

  /// `POST /membres/connexion` : connexion d'un membre déjà activé.
  Future<Map<String, Object?>> connexionMembre(
    String telephone,
    String motDePasse,
  ) => _postPublic('/membres/connexion', {
    'telephone': telephone,
    'mot_de_passe': motDePasse,
  }, messages: _messageMembre);

  /// `GET /membre/moi` : tontines, cotisations, bénéficiaires, accès MQTT.
  Future<Map<String, Object?>> lireMoi() async {
    final r = await _avecJeton(
      (h) => client.get(_uri('/membre/moi'), headers: h),
    );
    if (r.statusCode != 200) {
      throw http.ClientException(
        '${r.statusCode} : ${_detail(r)}',
        _uri('/membre/moi'),
      );
    }
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, Object?>;
  }

  /// `POST /connexion/oubli` : prévient l'organisatrice.
  Future<void> oubli(String email) =>
      _postPublic('/connexion/oubli', {'email': email});

  /// `POST /compte/mot-de-passe` : renvoie de nouveaux jetons (les anciens sont révoqués).
  Future<Map<String, Object?>> changerMotDePasse(
    String ancien,
    String nouveau,
  ) async {
    final r = await _reseau(
      () => _avecJeton(
        (h) => client.post(
          _uri('/compte/mot-de-passe'),
          headers: h,
          body: jsonEncode({'ancien': ancien, 'nouveau': nouveau}),
        ),
      ),
    );
    if (r.statusCode != 200) throw ErreurConnexion(_messageConnexion(r));
    return jsonDecode(r.body) as Map<String, Object?>;
  }

  /// `POST /deconnexion` : révoque les sessions côté serveur (téléphone perdu…).
  Future<void> deconnexion() async {
    await client
        .post(_uri('/deconnexion'), headers: _entetes)
        .timeout(delaiRequete);
  }

  Future<Map<String, Object?>> _postPublic(
    String chemin,
    Map<String, Object?> corps, {
    String Function(http.Response) messages = _messageConnexion,
  }) async {
    final r = await _reseau(
      () => client
          .post(
            _uri(chemin),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(corps),
          )
          .timeout(delaiRequete),
    );
    if (r.statusCode != 200) {
      throw ErreurConnexion(messages(r));
    }
    return jsonDecode(r.body) as Map<String, Object?>;
  }

  static String _messageActivation(http.Response r) => r.statusCode == 401
      ? 'Téléphone ou NPI incorrect. Ce sont ceux donnés au collecteur.'
      : _messageMembre(r);

  static String _messageMembre(http.Response r) => switch (r.statusCode) {
    401 => 'Téléphone ou mot de passe incorrect.',
    409 => 'Votre compte est déjà activé : connectez-vous.',
    422 =>
      'Vérifiez les champs (NPI à 10 chiffres, mot de passe de 8 caractères).',
    _ => _messageConnexion(r),
  };

  static Future<http.Response> _reseau(
    Future<http.Response> Function() f,
  ) async {
    try {
      return await f();
    } on TimeoutException {
      throw ErreurConnexion('Le service ne répond pas. Réessayez.');
    } on SocketException {
      throw ErreurConnexion(
        'Pas de réseau. La première connexion demande Internet.',
      );
    } on HandshakeException {
      throw ErreurConnexion('Connexion non sécurisée refusée.');
    } on http.ClientException {
      throw ErreurConnexion(
        'Pas de réseau. La première connexion demande Internet.',
      );
    }
  }

  static String _messageConnexion(http.Response r) => switch (r.statusCode) {
    401 => 'E-mail ou mot de passe incorrect.',
    429 => 'Trop d\'essais. Patientez quelques minutes.',
    422 => 'Le nouveau mot de passe doit avoir au moins 8 caractères.',
    _ => 'Erreur du service (${r.statusCode}). Réessayez.',
  };

  /// `PUT /cotisations/{id}` : idempotent, on peut le renvoyer sans risque (RG3).
  Future<ResultatEnvoi> envoyer(Cotisation c) =>
      _put('/cotisations/${c.id}', c.versJson());

  /// `PUT /tontines/{t}/membres/{m}` : inscription ou modification de fiche.
  /// Idempotent : même contexte et même auteur → même version → `doublon`.
  Future<ResultatEnvoi> ecrireFiche(ModificationFiche m) =>
      _put('/tontines/${m.tontine}/membres/${m.membre}', m.versJson());

  /// `PUT /engagements/{id}` : règlement signé à l'inscription. Idempotent.
  Future<ResultatEnvoi> engager(Engagement e) =>
      _put('/engagements/${e.id}', e.versJson());

  /// `PUT /signalements/{id}` : prévenir l'organisatrice. Idempotent.
  Future<ResultatEnvoi> signaler(Signalement s) =>
      _put('/signalements/${s.id}', s.versJson());

  /// `GET /tontines` : toutes les tontines connues du service.
  Future<List<Map<String, Object?>>> listerTontines() async {
    final r = await _avecJeton(
      (h) => client.get(_uri('/tontines'), headers: h),
    );
    if (r.statusCode != 200) {
      throw http.ClientException(
        '${r.statusCode} : ${_detail(r)}',
        _uri('/tontines'),
      );
    }
    return (jsonDecode(r.body) as List).cast<Map<String, Object?>>();
  }

  Future<ResultatEnvoi> _put(String chemin, Map<String, Object?> corps) async {
    final http.Response r;
    try {
      r = await _avecJeton(
        (h) => client.put(_uri(chemin), headers: h, body: jsonEncode(corps)),
      );
    } on TimeoutException {
      return Injoignable('délai de ${delaiRequete.inSeconds} s dépassé');
    } on SocketException catch (e) {
      return Injoignable('réseau : ${e.message}');
    } on HandshakeException catch (e) {
      return Injoignable('TLS : ${e.message}');
    } on http.ClientException catch (e) {
      return Injoignable('réseau : ${e.message}');
    }

    if (r.statusCode == 200) {
      return Acceptee(jsonDecode(r.body) as Map<String, Object?>);
    }
    if (codesDefinitifs.contains(r.statusCode)) {
      return Refusee(r.statusCode, _detail(r));
    }
    if (r.statusCode == 401) {
      // Session à renouveler : l'écriture reste en attente, elle partira après reconnexion.
      return Injoignable('session expirée : se reconnecter');
    }
    return Injoignable('réponse ${r.statusCode} : ${_detail(r)}');
  }

  /// `GET /tontines/{t}` : membres, montant, tour courant.
  Future<Map<String, Object?>> lireTontine(String tontine) =>
      _lireJson('/tontines/$tontine');

  /// `GET /tontines/{t}/tours/{n}` : solde, payés, manquants, bénéficiaire.
  Future<Map<String, Object?>> lireTour(String tontine, int tour) =>
      _lireJson('/tontines/$tontine/tours/$tour');

  Future<Map<String, Object?>> _lireJson(String chemin) async {
    final r = await _avecJeton((h) => client.get(_uri(chemin), headers: h));
    if (r.statusCode != 200) {
      throw http.ClientException(
        '${r.statusCode} : ${_detail(r)}',
        _uri(chemin),
      );
    }
    return jsonDecode(r.body) as Map<String, Object?>;
  }

  static String _detail(http.Response r) {
    try {
      final corps = jsonDecode(r.body);
      if (corps is Map && corps['detail'] != null) return '${corps['detail']}';
    } on FormatException {
      // corps non JSON : on rend le texte brut
    }
    return r.body;
  }
}
