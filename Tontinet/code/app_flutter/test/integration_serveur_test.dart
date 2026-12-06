// Essai de bout en bout contre la vraie grappe Docker, en HTTPS.
//
//   cd code && docker compose up -d && python3 scripts/demo_j2.py   (crée « femmes-zogbo »)
//   cd app_flutter && TONTINET_SERVEUR=https://localhost:8443 flutter test test/integration_serveur_test.dart
//
// Sans la variable TONTINET_SERVEUR, l'essai est ignoré.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/api.dart';
import 'package:tontinet/modeles.dart';
import 'package:tontinet/stockage.dart';
import 'package:tontinet/reglement.dart';
import 'package:tontinet/synchro.dart';
import 'package:uuid/uuid.dart';

/// Compte de test, créé par « l'organisatrice » (clé du laboratoire) : on ne
/// touche pas au compte de koffi, pour ne pas fermer sa session.
const collecteurEssai = 'essai.integration@example.com';

void main() {
  final adresse = Platform.environment['TONTINET_SERVEUR'];
  final ac = File('assets/ca.crt').readAsBytesSync();
  final cle = Platform.environment['CLE_ORGANISATRICE'] ?? 'organisatrice-labo';

  /// TP7 : compte confié à toutes les tontines, mot de passe provisoire changé,
  /// puis client authentifié (jeton dans l'en-tête Authorization).
  Future<Api> apiConnectee({List<String> aussi = const []}) async {
    final client = clientHttps(ac);
    final org = {
      'X-Cle-Organisatrice': cle,
      'Content-Type': 'application/json',
    };
    final tontines = (jsonDecode(
      (await client.get(Uri.parse('$adresse/tontines'), headers: org)).body,
    ) as List).map((t) => (t as Map)['id']).toSet()..addAll(aussi);
    final r = await client.put(
      Uri.parse('$adresse/collecteurs/$collecteurEssai'),
      headers: org,
      body: jsonEncode({
        'nom': 'Essai Intégration',
        'tontines': tontines.toList(),
        'mot_de_passe': 'provisoire-1',
      }),
    );
    expect(r.statusCode, 200, reason: r.body);
    final api = Api(adresse!, client);
    final j = await api.connexion(collecteurEssai, 'provisoire-1');
    expect(j['doit_changer'], isTrue);
    api.acces = j['acces'] as String;
    final k = await api.changerMotDePasse('provisoire-1', 'definitif-2026');
    api
      ..acces = k['acces'] as String
      ..rafraichissement = k['rafraichissement'] as String;
    return api;
  }

  test('sans jeton : refusé (401)', () async {
    final r = await clientHttps(ac).get(Uri.parse('$adresse/tontines'));
    expect(r.statusCode, 401);
  }, skip: adresse == null ? 'TONTINET_SERVEUR non défini' : false);

  test('mode avion, synchronisation, renvoi, solde au serveur', () async {
    sqfliteFfiInit();
    final stockage = await Stockage.ouvrir(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    final api = await apiConnectee();
    final t = await api.lireTontine('femmes-zogbo');
    final tour = t['tour_courant'] as int;
    final avant = (await api.lireTour('femmes-zogbo', tour))['solde'] as int;
    final payes = ((await api.lireTour('femmes-zogbo', tour))['payes'] as List)
        .toSet();
    final membres = (t['membres'] as List)
        .map((m) => (m as Map)['membre'] as String)
        .where((m) => !payes.contains(m))
        .take(3)
        .toList();
    expect(
      membres.length,
      3,
      reason: 'il faut 3 membres qui n\'ont pas encore payé',
    );

    // (a) mode avion : le serveur est injoignable (port fermé)
    final horsLigne = Synchroniseur(
      stockage,
      Api('https://localhost:1', clientHttps(ac)),
    );
    for (final m in membres) {
      await stockage.ajouter(
        Cotisation(
          id: const Uuid().v4(),
          tontine: 'femmes-zogbo',
          tour: tour,
          membre: m,
          montant: t['montant'] as int,
          collecteur: collecteurEssai,
          creeLe: DateTime.now().toIso8601String(),
        ),
      );
    }
    final b1 = await horsLigne.synchroniser();
    horsLigne.arreter();
    expect(b1.interruption, isNotNull);
    expect(await stockage.nombreEnAttente(), 3);

    // le réseau revient
    final synchro = Synchroniseur(stockage, api);
    final b2 = await synchro.synchroniser();
    expect(b2.envoyees, 3);
    expect(await stockage.nombreEnAttente(), 0);

    // (c) renvoi de la première (réponse perdue) : doublon, solde inchangé
    final premiere = (await stockage.toutes()).last;
    final r = await api.envoyer(premiere);
    expect(r, isA<Acceptee>());
    expect((r as Acceptee).doublon, isTrue);

    // (d) solde au serveur : +3 cotisations, ni perte ni doublon
    await Future<void>.delayed(const Duration(seconds: 2)); // anti-entropie
    final apres = (await api.lireTour('femmes-zogbo', tour))['solde'] as int;
    expect(apres, avant + 3 * (t['montant'] as int));
    synchro.arreter();
    await stockage.fermer();
  }, skip: adresse == null ? 'TONTINET_SERVEUR non défini' : false);

  test('fiche : prénom et âge modifiés sans connaître le numéro', () async {
    sqfliteFfiInit();
    final stockage = await Stockage.ouvrir(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
    );
    final api = await apiConnectee();
    Map<String, Object?> edwige(Map<String, Object?> t) =>
        (t['membres'] as List).cast<Map<String, Object?>>().firstWhere(
          (m) => m['membre'] == 'edwige',
        );
    final avant = edwige(await api.lireTontine('femmes-zogbo'));
    final age = 20 + DateTime.now().second; // change à chaque essai
    await stockage.ajouterModification(
      ModificationFiche(
        tontine: 'femmes-zogbo',
        membre: 'edwige',
        nom: 'Edwige',
        prenom: 'Mireille',
        age: age,
        contexte: (avant['contexte'] as Map).map(
          (k, v) => MapEntry(k as String, v as int),
        ),
        auteur: collecteurEssai,
        inscription: false,
        creeLe: DateTime.now().toIso8601String(),
      ),
    );
    final b = await Synchroniseur(stockage, api).synchroniser();
    expect(b.fiches, 1);
    final apres = edwige(await api.lireTontine('femmes-zogbo'));
    expect(apres['prenom'], 'Mireille');
    expect(apres['age'], age);
    expect(apres['telephone'], avant['telephone'], reason: 'numéro inchangé');
    expect(apres['en_conflit'], isFalse);
    await stockage.fermer();
  }, skip: adresse == null ? 'TONTINET_SERVEUR non défini' : false);

  test(
    'inscription dans une tontine pas encore lancée, puis signalement',
    () async {
      sqfliteFfiInit();
      final stockage = await Stockage.ouvrir(
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
      );
      // L'organisatrice crée la tontine (pas encore lancée) ; même contenu → doublon.
      final r = await clientHttps(ac).put(
        Uri.parse('$adresse/tontines/quartier-ahouansori'),
        headers: {
          'X-Cle-Organisatrice': cle,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'nom': 'Quartier Ahouansori',
          'montant': 1000,
          'nb_membres': 12,
        }),
      );
      expect(r.statusCode, 200, reason: r.body);
      // Créée à l'instant : une réplique suiveuse peut ne pas encore la lister.
      final api = await apiConnectee(aussi: ['quartier-ahouansori']);
      final t = await api.lireTontine('quartier-ahouansori');
      expect(
        t['phase'],
        'CREEE',
        reason: 'tontine de test créée avant le lancement',
      );
      final id = 'essai-${DateTime.now().millisecondsSinceEpoch % 100000}';
      final pleine = (t['membres'] as List).length >= (t['nb_membres'] as int);
      await stockage.ajouterModification(
        ModificationFiche(
          tontine: 'quartier-ahouansori',
          membre: id,
          nom: 'Essai',
          prenom: 'Inès',
          age: 30,
          telephone: '0197001122',
          npi: '1234567890',
          quartier: 'Ahouansori',
          profession: 'Coiffeuse',
          contexte: const {},
          auteur: collecteurEssai,
          inscription: true,
          creeLe: DateTime.now().toIso8601String(),
        ),
      );
      await stockage.ajouterSignalement(
        Signalement(
          id: const Uuid().v4(),
          tontine: 'quartier-ahouansori',
          collecteur: collecteurEssai,
          message: 'Essai de signalement',
          membre: id,
          creeLe: DateTime.now().toIso8601String(),
        ),
      );
      final reglement = reglementDe(t.cast<String, Object?>());
      await stockage.ajouterEngagement(
        Engagement(
          id: const Uuid().v4(),
          tontine: 'quartier-ahouansori',
          membre: id,
          reglementVersion: reglement.version,
          reglementEmpreinte: reglement.empreinte,
          signaturePng: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
          collecteur: collecteurEssai,
          signeLe: DateTime.now().toIso8601String(),
        ),
      );
      final b = await Synchroniseur(stockage, api).synchroniser();
      expect(b.signalements, 1);
      if (pleine) {
        expect(
          b.rejetees,
          1,
          reason: 'tontine complète : inscription refusée (409)',
        );
      } else {
        expect(b.fiches, 1);
        final apres = await api.lireTontine('quartier-ahouansori');
        final m = (apres['membres'] as List).cast<Map>().firstWhere(
          (m) => m['membre'] == id,
        );
        expect(
          (m['prenom'], m['age'], m['telephone']),
          ('Inès', 30, '******1122'),
        );
        expect(
          (m['npi'], m['quartier'], m['profession'], m['signe']),
          ('*******890', 'Ahouansori', 'Coiffeuse', true),
        );
        expect(b.engagements, 1);
      }
      await stockage.fermer();
    },
    skip: adresse == null ? 'TONTINET_SERVEUR non défini' : false,
  );
}
