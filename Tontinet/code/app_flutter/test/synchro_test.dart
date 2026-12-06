// Tests de la base locale, du client REST et du synchroniseur (TP6).
// Le serveur est simulé par un MockClient : on contrôle ses réponses et ses pannes.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/api.dart';
import 'package:tontinet/modeles.dart';
import 'package:tontinet/stockage.dart';
import 'package:tontinet/synchro.dart';

/// Serveur simulé : garde les cotisations reçues par identifiant (comme le G-Set).
class ServeurSimule {
  final recues = <String, Map<String, dynamic>>{};
  final requetes = <String>[];
  bool enPanne = false;

  /// Identifiants pour lesquels la réponse « se perd » après l'enregistrement.
  final reponsesPerdues = <String>{};

  /// Membres refusés par le serveur (404 : pas membre de la tontine).
  final inconnus = <String>{};

  int get solde => recues.values.fold(0, (s, c) => s + (c['montant'] as int));

  late final client = MockClient((req) async {
    final id = req.url.pathSegments.last;
    requetes.add(id);
    if (enPanne) throw const SocketException('Connection refused');
    final corps = jsonDecode(req.body) as Map<String, dynamic>;
    if (inconnus.contains(corps['membre'])) {
      return http.Response(
        jsonEncode({'detail': "${corps['membre']} n'est pas membre"}),
        404,
      );
    }
    final doublon = recues.containsKey(id);
    recues[id] = corps;
    if (reponsesPerdues.remove(id)) {
      throw http.ClientException('connexion coupée avant la réponse');
    }
    return http.Response(
      jsonEncode({'id': id, 'doublon': doublon, 'solde_tour': solde}),
      200,
    );
  });
}

int _n = 0;
Cotisation nouvelle(String membre) => Cotisation(
  id: 'c${++_n}',
  tontine: 'femmes-zogbo',
  tour: 1,
  membre: membre,
  montant: 2000,
  collecteur: 'koffi',
  creeLe: DateTime.now().toIso8601String(),
);

void main() {
  sqfliteFfiInit();
  late Stockage stockage;
  late ServeurSimule serveur;
  late Synchroniseur synchro;

  setUp(() async {
    stockage = await Stockage.ouvrir(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    serveur = ServeurSimule();
    synchro = Synchroniseur(
      stockage,
      Api('https://serveur', serveur.client),
      reculMin: const Duration(milliseconds: 20),
      reculMax: const Duration(milliseconds: 160),
    );
  });

  tearDown(() async {
    synchro.arreter();
    await stockage.fermer();
  });

  test('la saisie est gardée en local, dans l\'ordre de saisie', () async {
    for (final m in ['fatou', 'aicha', 'mariam']) {
      await stockage.ajouter(nouvelle(m));
    }
    final file = await stockage.enAttente();
    expect(file.map((c) => c.membre), ['fatou', 'aicha', 'mariam']);
    expect(await stockage.nombreEnAttente(), 3);
  });

  test('essai (a) mode avion : 3 saisies, puis le réseau revient', () async {
    serveur.enPanne = true;
    for (final m in ['fatou', 'aicha', 'mariam']) {
      await stockage.ajouter(nouvelle(m));
    }
    final b1 = await synchro.synchroniser();
    expect(b1.interruption, isNotNull);
    expect(await stockage.nombreEnAttente(), 3);
    // arrêt au premier échec réseau : une seule tentative, pas trois
    expect(serveur.requetes.length, 1);

    serveur.enPanne = false;
    final b2 = await synchro.synchroniser();
    expect(b2.envoyees, 3);
    expect(await stockage.nombreEnAttente(), 0);
    expect(serveur.solde, 6000);
    // envoyées dans l'ordre de saisie
    expect(serveur.recues.values.map((c) => c['membre']), [
      'fatou',
      'aicha',
      'mariam',
    ]);
  });

  test('essai (b) serveur coupé pendant une synchronisation', () async {
    for (final m in ['fatou', 'aicha', 'mariam']) {
      await stockage.ajouter(nouvelle(m));
    }
    // le serveur tombe après la 1re cotisation
    final client = MockClient((req) async {
      final r = await serveur.client.send(
        http.Request(req.method, req.url)..body = req.body,
      );
      serveur.enPanne = true;
      return http.Response.fromStream(r);
    });
    final s = Synchroniseur(
      stockage,
      Api('https://serveur', client),
      reculMin: const Duration(milliseconds: 20),
    );
    final b = await s.synchroniser();
    s.arreter();
    expect(b.envoyees, 1);
    expect(await stockage.nombreEnAttente(), 2);

    serveur.enPanne = false;
    await synchro.synchroniser();
    expect(await stockage.nombreEnAttente(), 0);
    expect(serveur.recues.length, 3);
    expect(serveur.solde, 6000);
  });

  test('essai (c) réponse perdue (application tuée) : renvoi reconnu comme doublon', () async {
    final c = nouvelle('fatou');
    await stockage.ajouter(c);
    serveur.reponsesPerdues.add(c.id);
    await synchro.synchroniser(); // le serveur l'a, le téléphone ne le sait pas
    expect(await stockage.nombreEnAttente(), 1);

    final b = await synchro.synchroniser(); // redémarrage : même identifiant
    expect(b.doublons, 1);
    final locale = (await stockage.toutes()).single;
    expect(locale.etat, EtatCotisation.synchronisee);
    expect(locale.doublon, isTrue);
    expect(serveur.solde, 2000, reason: 'comptée une seule fois (RG3)');
  });

  test('un refus définitif ne bloque pas la file', () async {
    serveur.inconnus.add('inconnue');
    await stockage.ajouter(nouvelle('inconnue'));
    await stockage.ajouter(nouvelle('fatou'));
    final b = await synchro.synchroniser();
    expect(b.rejetees, 1);
    expect(b.envoyees, 1);
    final toutes = await stockage.toutes();
    expect(
      toutes.firstWhere((c) => c.membre == 'inconnue').etat,
      EtatCotisation.rejetee,
    );
    expect(
      toutes.firstWhere((c) => c.membre == 'inconnue').motif,
      startsWith('404'),
    );
  });

  test('une seule synchronisation à la fois', () async {
    await stockage.ajouter(nouvelle('fatou'));
    final a = synchro.synchroniser();
    final b = synchro.synchroniser();
    expect(identical(a, b), isTrue);
    await a;
    expect(serveur.requetes.length, 1);
  });

  test('recul exponentiel puis reprise automatique', () async {
    serveur.enPanne = true;
    await stockage.ajouter(nouvelle('fatou'));
    final reculs = <int>[];
    for (var i = 0; i < 5; i++) {
      await synchro.synchroniser();
      reculs.add(synchro.recul!.inMilliseconds);
    }
    expect(reculs, [
      20,
      40,
      80,
      160,
      160,
    ], reason: 'double à chaque échec, plafonné');

    serveur.enPanne = false; // le minuteur relance seul la synchronisation
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(await stockage.nombreEnAttente(), 0);
    expect(
      synchro.recul,
      isNull,
      reason: 'après un succès, le recul repart du début',
    );
  });

  test('Api : 409 définitif ; 5xx, 400, 401, 429 réessayés', () async {
    var code = 409;
    final api = Api(
      'https://s',
      MockClient(
        (_) async =>
            http.Response(jsonEncode({'detail': 'tour déjà versé'}), code),
      ),
    );
    final r409 = await api.envoyer(nouvelle('fatou'));
    expect(r409, isA<Refusee>());
    expect((r409 as Refusee).conflit, isTrue);
    expect(r409.motif, 'tour déjà versé');
    for (code in [503, 400, 401, 429]) {
      expect(
        await api.envoyer(nouvelle('fatou')),
        isA<Injoignable>(),
        reason: '$code : on garde la cotisation et on réessaiera',
      );
    }
  });

  test('fiches : modification gardée hors ligne puis envoyée après les cotisations', () async {
    final ordre = <String>[];
    var panne = true;
    final client = MockClient((req) async {
      if (panne) throw const SocketException('Connection refused');
      ordre.add(req.url.path);
      if (req.url.path.contains('/membres/')) {
        final corps = jsonDecode(req.body) as Map<String, dynamic>;
        expect(
          corps.containsKey('telephone'),
          isFalse,
          reason: 'numéro inchangé : non envoyé',
        );
        expect(corps['contexte'], {'koffi': 1});
        return http.Response(
          jsonEncode({
            'statut': 'nouvelle',
            'doublon': false,
            'en_conflit': true,
            'contexte': {'koffi': 2, 'yao': 1},
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({'doublon': false, 'solde_tour': 2000}),
        200,
      );
    });
    final s = Synchroniseur(
      stockage,
      Api('https://s', client),
      reculMin: const Duration(milliseconds: 20),
    );
    await stockage.ajouterModification(
      ModificationFiche(
        tontine: 'femmes-zogbo',
        membre: 'awa',
        nom: 'Houngbo',
        prenom: 'Awa',
        age: 34,
        contexte: {'koffi': 1},
        auteur: 'koffi',
        inscription: false,
        creeLe: DateTime.now().toIso8601String(),
      ),
    );
    await stockage.ajouter(nouvelle('fatou'));
    expect(await stockage.nombreEnAttente(), 2);

    expect((await s.synchroniser()).interruption, isNotNull);
    expect(await stockage.nombreEnAttente(), 2);

    panne = false;
    final b = await s.synchroniser();
    s.arreter();
    expect(ordre, [
      '/cotisations/${(await stockage.toutes()).single.id}',
      '/tontines/femmes-zogbo/membres/awa',
    ]);
    expect(b.fiches, 1);
    expect(b.conflits, 1);
    final m = (await stockage.modifications()).single;
    expect(m.etat, EtatCotisation.synchronisee);
    expect(m.enConflit, isTrue);
    expect(await stockage.nombreEnAttente(), 0);
  });

  test('plusieurs tontines en cache', () async {
    await stockage.garderTontine({'id': 'a', 'nom': 'A'});
    await stockage.garderTontine({'id': 'b', 'nom': 'B'});
    await stockage.garderTontine({'id': 'a', 'nom': 'A bis'});
    expect(await stockage.mesTontines(), ['a', 'b']);
    expect((await stockage.tontine('a'))!['nom'], 'A bis');
    await stockage.retirerTontine('a');
    expect(await stockage.mesTontines(), ['b']);
  });
}
