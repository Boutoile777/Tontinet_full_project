/// Portail membre (RG6) : le membre ne saisit rien. Il voit ses tontines, ses
/// cotisations, le bénéficiaire de chaque tour, et reçoit ses notifications.
///
/// - Première connexion : téléphone + NPI (ceux de sa fiche, saisis par le
///   collecteur à l'inscription) ; il choisit son mot de passe.
/// - Notifications : abonnement MQTT (sur TLS, QoS 1, session persistante) à
///   SES sujets seulement ; le courtier refuse les autres (RG7). Une
///   notification reçue deux fois (au moins une fois) n'est gardée qu'une fois
///   (`id_evenement`). Session persistante : ce qui arrive téléphone éteint est
///   remis à la reconnexion (activité 2.6 du cours).
/// - Les données lues sont gardées dans la base chiffrée : consultables hors ligne.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import 'api.dart';
import 'coffre.dart';
import 'collecte.dart' show adresseDuService;
import 'stockage.dart';
import 'theme.dart' show francs;

enum GenreNotification { cotisation, monTour, fiche, versement }

class NotificationMembre {
  const NotificationMembre(this.genre, this.titre, this.texte);
  final GenreNotification genre;
  final String titre;
  final String texte;
}

/// Réception des notifications : MQTT en vrai, simulée dans les tests.
abstract class Recepteur {
  Future<void> ouvrir({
    required String hote,
    required int port,
    required String utilisateur,
    required String motDePasse,
    required List<String> sujets,
    required void Function(String sujet, Map<String, Object?> corps) surMessage,
    required void Function(bool connecte) surEtat,
  });
  Future<void> fermer();
}

class RecepteurMqtt implements Recepteur {
  RecepteurMqtt(this.certificatAc);
  final List<int> certificatAc;
  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage>>>? _abonnement;

  @override
  Future<void> ouvrir({
    required String hote,
    required int port,
    required String utilisateur,
    required String motDePasse,
    required List<String> sujets,
    required void Function(String sujet, Map<String, Object?> corps) surMessage,
    required void Function(bool connecte) surEtat,
  }) async {
    await fermer();
    // Identifiant de client stable + pas de « clean session » : le courtier
    // garde les messages QoS 1 pendant que le téléphone est éteint.
    final c = MqttServerClient.withPort(hote, utilisateur, port)
      ..secure = true
      ..securityContext = (SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(certificatAc))
      ..keepAlivePeriod = 30
      ..autoReconnect = true
      ..resubscribeOnAutoReconnect = true
      ..logging(on: false)
      ..setProtocolV311()
      ..connectionMessage = MqttConnectMessage()
          .withClientIdentifier(utilisateur)
          .authenticateAs(utilisateur, motDePasse)
      ..onConnected = (() => surEtat(true))
      ..onAutoReconnected = (() => surEtat(true))
      ..onAutoReconnect = (() => surEtat(false))
      ..onDisconnected = (() => surEtat(false));
    _client = c;
    // Le compte MQTT vient d'être créé par le serveur : quelques essais.
    for (var essai = 1; ; essai++) {
      try {
        await c.connect();
        break;
      } on Exception {
        if (essai == 5) {
          surEtat(false);
          return;
        }
        await Future<void>.delayed(Duration(milliseconds: 400 * essai));
      }
    }
    for (final s in sujets) {
      c.subscribe(s, MqttQos.atLeastOnce);
    }
    _abonnement = c.updates?.listen((messages) {
      for (final m in messages) {
        final publie = m.payload as MqttPublishMessage;
        final texte = utf8.decode(publie.payload.message);
        try {
          surMessage(m.topic, jsonDecode(texte) as Map<String, Object?>);
        } on FormatException {
          // message illisible : ignoré
        }
      }
    });
    surEtat(true);
  }

  @override
  Future<void> fermer() async {
    await _abonnement?.cancel();
    _abonnement = null;
    _client?.autoReconnect = false;
    _client?.disconnect();
    _client = null;
  }
}

class EspaceMembre extends ChangeNotifier {
  EspaceMembre(
    this.stockage,
    this.certificatAc, {
    Coffre? coffre,
    this.client,
    Recepteur? recepteur,
  }) : coffre = coffre ?? const CoffreSecurise(),
       recepteur = recepteur ?? RecepteurMqtt(certificatAc);

  final Stockage stockage;
  final List<int> certificatAc;
  final Coffre coffre;
  final http.Client? client;
  final Recepteur recepteur;

  late final Api api =
      Api(adresseDuService(), client ?? clientHttps(certificatAc))
        ..surNouveauxJetons = _garderJetons
        ..surSessionPerdue = _sessionPerdue;

  bool pret = false;
  bool connecte = false;

  /// Réponse de `GET /membre/moi` (dernier état connu, gardé hors ligne).
  Map<String, Object?>? moi;
  List<Map<String, Object?>> notifications = [];
  bool enLigne = false;
  bool notificationsActives = false;
  String? erreur;

  /// Dernière notification arrivée pendant que l'application est ouverte.
  Map<String, Object?>? derniere;

  List<Map<String, Object?>> get tontines =>
      ((moi?['tontines'] as List?) ?? const []).cast<Map<String, Object?>>();
  int get nonLues => notifications.where((n) => n['lue'] != true).length;

  static const _cleAcces = 'membre_acces';
  static const _cleRafraichissement = 'membre_rafraichissement';

  Future<void> demarrer() async {
    api.acces = await coffre.lire(_cleAcces);
    api.rafraichissement = await coffre.lire(_cleRafraichissement);
    connecte = api.rafraichissement != null;
    final cache = await stockage.lire('membre_moi');
    final lu = cache == null ? null : jsonDecode(cache);
    if (lu is Map) moi = lu.cast<String, Object?>();
    notifications = await stockage.notifications();
    pret = true;
    notifyListeners();
    if (connecte) unawaited(actualiser());
  }

  Future<void> _garderJetons(Map<String, Object?> j) async {
    await coffre.ecrire(_cleAcces, j['acces'] as String);
    await coffre.ecrire(_cleRafraichissement, j['rafraichissement'] as String);
  }

  void _sessionPerdue() {
    unawaited(_oublierSession());
  }

  Future<void> _oublierSession() async {
    await recepteur.fermer();
    await coffre.effacer(_cleAcces);
    await coffre.effacer(_cleRafraichissement);
    api
      ..acces = null
      ..rafraichissement = null;
    connecte = false;
    notificationsActives = false;
    notifyListeners();
  }

  Future<String?> _ouvrirSession(
    Future<Map<String, Object?>> Function() appel,
  ) async {
    try {
      final j = await appel();
      api
        ..acces = j['acces'] as String
        ..rafraichissement = j['rafraichissement'] as String;
      await _garderJetons(j);
      connecte = true;
      erreur = null;
      notifyListeners();
      await actualiser();
      return null;
    } on ErreurConnexion catch (e) {
      return e.message;
    }
  }

  /// Première connexion : téléphone + NPI, et le mot de passe choisi.
  Future<String?> activer(String telephone, String npi, String motDePasse) =>
      _ouvrirSession(() => api.activerMembre(telephone, npi, motDePasse));

  Future<String?> seConnecter(String telephone, String motDePasse) =>
      _ouvrirSession(() => api.connexionMembre(telephone, motDePasse));

  /// Relit l'état au serveur (et rouvre l'abonnement MQTT). Hors ligne, on garde
  /// le dernier état connu.
  Future<void> actualiser() async {
    try {
      final m = await api.lireMoi();
      moi = m;
      enLigne = true;
      erreur = null;
      await stockage.ecrire('membre_moi', jsonEncode(m));
      notifyListeners();
      final mqtt = m['mqtt'] as Map<String, Object?>;
      if (!notificationsActives) {
        await recepteur.ouvrir(
          hote: Uri.parse(api.adresse).host,
          port: mqtt['port'] as int,
          utilisateur: mqtt['utilisateur'] as String,
          motDePasse: mqtt['mot_de_passe'] as String,
          sujets: (mqtt['sujets'] as List).cast<String>(),
          surMessage: _recevoir,
          surEtat: (ok) {
            notificationsActives = ok;
            notifyListeners();
          },
        );
      }
    } on Exception catch (e) {
      enLigne = false;
      if (e is http.ClientException && e.message.startsWith('401')) return;
      erreur = moi == null
          ? 'Pas de réseau : vos tontines s\'afficheront dès la connexion.'
          : null;
      notifyListeners();
    }
  }

  Future<void> _recevoir(String sujet, Map<String, Object?> corps) async {
    final id = corps['id_evenement'] as String? ?? '$sujet/${corps.hashCode}';
    final nouvelle = await stockage.ajouterNotification(id, sujet, corps);
    if (!nouvelle) return; // déjà reçue : QoS 1 peut livrer deux fois
    notifications = await stockage.notifications();
    derniere = corps;
    notifyListeners();
    unawaited(actualiser()); // soldes et bénéficiaires à jour
  }

  Future<void> marquerLues() async {
    await stockage.marquerNotificationsLues();
    notifications = await stockage.notifications();
    notifyListeners();
  }

  /// Tontine affichée (le membre peut en avoir plusieurs).
  String? tontineChoisie;

  Map<String, Object?>? get tontine {
    final ts = tontines;
    if (ts.isEmpty) return null;
    return ts.where((t) => t['id'] == tontineChoisie).firstOrNull ?? ts.first;
  }

  void choisirTontine(String id) {
    tontineChoisie = id;
    notifyListeners();
  }

  /// Prénom et nom du membre (tels qu'inscrits par le collecteur).
  String get monNom {
    final infos = tontine?['mes_infos'] as Map?;
    final n = '${infos?['prenom'] ?? ''} ${infos?['nom'] ?? ''}'.trim();
    return n.isEmpty ? (tontine?['mon_nom'] as String? ?? '') : n;
  }

  /// Ce qu'une notification veut dire pour le membre : genre (pour l'icône et
  /// la couleur), titre et texte.
  NotificationMembre decrire(Map<String, Object?> n) {
    final t = tontines.where((t) => t['id'] == n['tontine']).firstOrNull;
    final nomTontine = '${t?['nom'] ?? n['tontine']}';
    final montant = n['montant'] is int ? francs(n['montant'] as int) : '';
    final pourMoi = t != null && n['beneficiaire'] == t['membre'];
    return switch (n['type']) {
      'cotisation_enregistree' => NotificationMembre(
        GenreNotification.cotisation,
        'Cotisation enregistrée',
        '$montant pour le tour ${n['tour']} · $nomTontine',
      ),
      'votre_tour' => NotificationMembre(
        GenreNotification.monTour,
        'C\'est votre tour !',
        'Vous recevez $montant à la fin du tour ${n['tour']} · $nomTontine',
      ),
      'fiche_modifiee' => NotificationMembre(
        GenreNotification.fiche,
        'Votre fiche a été modifiée',
        '${_liste((n['champs'] as List?)?.cast<String>() ?? const [])} '
            'par ${n['par'] ?? 'votre collecteur'}. Si ce n\'est pas vous, prévenez votre collecteur.',
      ),
      'beneficiaire_designe' when pourMoi => NotificationMembre(
        GenreNotification.monTour,
        'Cagnotte versée',
        '$montant vous ont été versés (tour ${n['tour']}) · $nomTontine',
      ),
      'beneficiaire_designe' => NotificationMembre(
        GenreNotification.versement,
        'Cagnotte du tour ${n['tour']} versée',
        '${_nomBeneficiaire(t, n)} a reçu $montant · $nomTontine',
      ),
      _ => NotificationMembre(
        GenreNotification.versement,
        'Nouvelle information',
        nomTontine,
      ),
    };
  }

  static String _liste(List<String> champs) {
    if (champs.isEmpty) return 'Informations modifiées';
    final premier = champs.first[0].toUpperCase() + champs.first.substring(1);
    final tous = [premier, ...champs.skip(1)];
    final texte = tous.length == 1
        ? tous.first
        : '${tous.sublist(0, tous.length - 1).join(', ')} et ${tous.last}';
    return '$texte ${tous.length == 1 ? 'modifié' : 'modifiés'}';
  }

  static String _nomBeneficiaire(Map<String, Object?>? t, Map n) {
    final tours = ((t?['tours'] as List?) ?? const [])
        .cast<Map<String, Object?>>();
    return '${tours.where((x) => x['numero'] == n['tour']).firstOrNull?['beneficiaire_nom'] ?? n['beneficiaire']}';
  }

  /// Changer son mot de passe : les autres sessions sont fermées, celle-ci
  /// reçoit de nouveaux jetons. Renvoie un message d'erreur, ou null.
  Future<String?> changerMotDePasse(String ancien, String nouveau) async {
    try {
      final j = await api.changerMotDePasse(ancien, nouveau);
      api
        ..acces = j['acces'] as String
        ..rafraichissement = j['rafraichissement'] as String;
      await _garderJetons(j);
      notificationsActives = false; // le mot de passe MQTT change aussi
      await recepteur.fermer();
      await actualiser();
      return null;
    } on ErreurConnexion catch (e) {
      return e.message == 'E-mail ou mot de passe incorrect.'
          ? 'Mot de passe actuel incorrect.'
          : e.message;
    }
  }

  Future<void> seDeconnecter() async {
    try {
      await api.deconnexion();
    } on Exception {
      // hors ligne : la session est quand même oubliée sur le téléphone
    }
    await stockage.effacerNotifications();
    await stockage.ecrire('membre_moi', 'null');
    moi = null;
    notifications = [];
    await _oublierSession();
  }

  /// Vrai après `dispose` : une réponse réseau ou une déconnexion MQTT qui
  /// arrive ensuite ne doit plus rien prévenir.
  bool _fini = false;

  @override
  void notifyListeners() {
    if (!_fini) super.notifyListeners();
  }

  @override
  void dispose() {
    _fini = true;
    unawaited(recepteur.fermer());
    super.dispose();
  }
}
