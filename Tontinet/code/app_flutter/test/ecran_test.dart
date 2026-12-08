// Tests de l'interface du collecteur. Dans les tests de widgets, le réseau est
// coupé (toute requête répond 400) : c'est exactement le mode avion.
import 'dart:io';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/coffre.dart';
import 'package:tontinet/main.dart';
import 'package:tontinet/stockage.dart';
import 'package:tontinet/theme.dart';

Future<Stockage> preparer(
  WidgetTester tester, {
  bool avecTontine = true,
  bool identifie = true,
  String phase = 'LANCEE',
}) async {
  sqfliteFfiInit();
  final stockage = (await tester.runAsync(
    () => Stockage.ouvrir(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
  ))!;
  await tester.runAsync(() async {
    await stockage.ecrire('portail', 'collecteur'); // espace déjà choisi
    if (identifie) await stockage.ecrire('collecteur', 'koffi');
    if (avecTontine) {
      await stockage.garderTontine({
        'id': 'femmes-zogbo',
        'nom': 'Femmes de Zogbo',
        'montant': 2000,
        'phase': phase,
        'nb_membres': 3,
        'tour_courant': 1,
        'ordre': ['rachida', 'fatou', 'awa'],
        'membres': [
          {'membre': 'rachida', 'nom': 'Rachida'},
          {'membre': 'fatou', 'nom': 'Fatou'},
          {'membre': 'awa', 'nom': 'Awa'},
        ],
      });
    }
  });
  return stockage;
}

Future<void> attendre(WidgetTester tester, [int ms = 400]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Session déjà ouverte sur le téléphone (jetons dans le coffre).
CoffreMemoire coffreConnecte() => CoffreMemoire({
  'acces': 'jeton-acces',
  'rafraichissement': 'jeton-rafraichissement',
});

Future<void> lancer(
  WidgetTester tester,
  Stockage stockage, {
  Coffre? coffre,
  http.Client? client,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ApplicationTontiNet(
      stockage: stockage,
      certificatAc: File('assets/ca.crt').readAsBytesSync(),
      coffre: coffre ?? coffreConnecte(),
      client: client,
    ),
  );
  await attendre(tester);
}

Future<void> fermer(WidgetTester tester, Stockage stockage) async {
  await tester.pumpWidget(
    const SizedBox(),
  ); // démonte l'écran (arrête les minuteurs)
  await tester.runAsync(stockage.fermer);
}

void main() {
  test('formats : francs et code de reçu', () {
    expect(francs(20000), '20 000 F');
    expect(francs(500), '500 F');
    expect(codeRecu('4b27c7ce-1234-5678-9abc-def012345678'), '4B27-C7CE');
  });

  testWidgets('premier lancement : invitation à charger la tontine', (
    tester,
  ) async {
    final stockage = await preparer(tester, avecTontine: false);
    await lancer(tester, stockage);
    expect(find.byKey(const Key('charger')), findsOneWidget);
    await fermer(tester, stockage);
  });

  testWidgets('encaisser hors ligne en deux gestes, avec reçu', (tester) async {
    final stockage = await preparer(tester);
    await lancer(tester, stockage);

    expect(
      find.text('Femmes de Zogbo'),
      findsWidgets,
    ); // carte du tour + barre de titre
    expect(find.text('0/3'), findsOneWidget);
    expect(find.textContaining('Bénéficiaire : Rachida'), findsOneWidget);

    // geste 1 : toucher le membre ; geste 2 : confirmer
    await tester.tap(find.text('Fatou'));
    await tester.pumpAndSettle();
    expect(find.text('Espèces reçues de Fatou ?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirmer')));
    await attendre(tester, 600);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    // reçu avec code court
    expect(find.text('Payé, cotisation enregistrée'), findsOneWidget);
    expect(find.byKey(const Key('code-recu')), findsOneWidget);
    await tester.tap(find.byKey(const Key('terminer')));
    await attendre(tester);

    // Fatou passe dans « Ont payé », en attente d'envoi ; la progression avance
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Payé · en attente d\'envoi'), findsOneWidget);
    expect(find.textContaining('1 en attente'), findsWidgets);

    // onglet Journal
    await tester.tap(find.text('Journal'));
    await tester.pump();
    expect(find.byKey(const Key('nombre-attente')), findsOneWidget);
    expect(find.text('en attente'), findsOneWidget);

    await fermer(tester, stockage);
  });

  testWidgets('membres : modifier prénom, nom et âge hors ligne', (
    tester,
  ) async {
    final stockage = await preparer(tester);
    await lancer(tester, stockage);
    await tester.tap(find.text('Membres'));
    await tester.pumpAndSettle();
    expect(find.text('3 participant(s) · Femmes de Zogbo'), findsOneWidget);

    await tester.tap(find.text('Awa'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('champ-prenom')), 'Awa');
    await tester.enterText(find.byKey(const Key('champ-nom')), 'Houngbo');
    await tester.enterText(find.byKey(const Key('champ-age')), '34');
    await tester.tap(find.byKey(const Key('enregistrer-fiche')));
    await attendre(tester, 600);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    // la fiche est à jour tout de suite, la modification attend d'être envoyée
    expect(find.text('Awa Houngbo'), findsOneWidget);
    expect(find.text('34 ans'), findsOneWidget);
    final m = (await tester.runAsync(stockage.modificationsEnAttente))!.single;
    expect((m.nom, m.prenom, m.age, m.telephone), ('Houngbo', 'Awa', 34, null));
    await fermer(tester, stockage);
  });

  testWidgets('tontines : passer de l\'une à l\'autre sans réseau', (
    tester,
  ) async {
    final stockage = await preparer(tester);
    await tester.runAsync(
      () => stockage.garderTontine({
        'id': 'quartier-ahouansori',
        'nom': 'Quartier Ahouansori',
        'montant': 5000,
        'nb_membres': 2,
        'tour_courant': 1,
        'phase': 'LANCEE',
        'membres': [
          {'membre': 'kossi', 'nom': 'Kossi'},
          {'membre': 'yao', 'nom': 'Yao'},
        ],
      }),
    );
    await lancer(tester, stockage);
    await tester.tap(find.text('Tontines'));
    await tester.pumpAndSettle();
    expect(find.text('Femmes de Zogbo'), findsWidgets);
    expect(find.text('Quartier Ahouansori'), findsOneWidget);

    await tester.tap(find.byKey(const Key('tontine-quartier-ahouansori')));
    await attendre(tester);
    // retour à la collecte, sur la nouvelle tontine
    expect(find.text('0/2'), findsOneWidget);
    expect(find.text('Kossi'), findsOneWidget);
    expect(
      await tester.runAsync(() => stockage.lire('tontine_id')),
      'quartier-ahouansori',
    );
    await fermer(tester, stockage);
  });

  testWidgets('sans session : écran de connexion, erreur, puis connexion', (
    tester,
  ) async {
    final stockage = await preparer(tester, identifie: false);
    final coffre = CoffreMemoire();
    final serveur = MockClient((r) async {
      if (r.url.path == '/connexion') {
        final corps = jsonDecode(r.body) as Map;
        expect(
          corps['email'],
          'koffi@example.com',
          reason: 'e-mail envoyé en minuscules',
        );
        if (corps['mot_de_passe'] != 'MonCode2026') {
          return http.Response(
            jsonEncode({'detail': 'identifiant ou mot de passe incorrect'}),
            401,
          );
        }
        return http.Response(
          jsonEncode({
            'acces': 'A1',
            'rafraichissement': 'R1',
            'expire_dans': 900,
            'doit_changer': false,
            'collecteur': {
              'id': 'koffi@example.com',
              'nom': 'Koffi Agbo',
              'tontines': ['femmes-zogbo'],
            },
          }),
          200,
        );
      }
      if (r.url.path == '/tontines/femmes-zogbo') {
        expect(
          r.headers['Authorization'],
          'Bearer A1',
          reason: 'jeton joint à la requête',
        );
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'id': 'femmes-zogbo',
              'nom': 'Femmes de Zogbo',
              'montant': 2000,
              'phase': 'LANCEE',
              'nb_membres': 3,
              'tour_courant': 1,
              'ordre': ['rachida', 'fatou', 'awa'],
              'membres': [
                {'membre': 'rachida', 'nom': 'Rachida'},
                {'membre': 'fatou', 'nom': 'Fatou'},
                {'membre': 'awa', 'nom': 'Awa'},
              ],
            }),
          ),
          200,
        );
      }
      return http.Response('{}', 503); // le reste : service indisponible
    });
    await lancer(tester, stockage, coffre: coffre, client: serveur);
    expect(find.byKey(const Key('se-connecter')), findsOneWidget);
    expect(find.text('Espace collecteur'), findsOneWidget);
    expect(
      find.byIcon(Icons.savings_rounded),
      findsNothing,
      reason: 'le nom seul, sans icône',
    );

    await tester.enterText(find.byKey(const Key('email')), 'Koffi@Example.com');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('mot-de-passe')),
        matching: find.byType(TextField),
      ),
      'faux',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('se-connecter')));
    await attendre(tester);
    expect(find.text('E-mail ou mot de passe incorrect.'), findsOneWidget);
    expect(coffre.valeurs, isEmpty);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('mot-de-passe')),
        matching: find.byType(TextField),
      ),
      'MonCode2026',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('se-connecter')));
    await attendre(tester);
    await attendre(tester);
    expect(find.text('Femmes de Zogbo'), findsWidgets);
    expect(
      coffre.valeurs['acces'],
      'A1',
      reason: 'jetons dans le coffre sécurisé',
    );
    expect(coffre.valeurs['rafraichissement'], 'R1');
    expect(
      await tester.runAsync(() => stockage.lire('collecteur')),
      'koffi@example.com',
    );
    expect(
      await tester.runAsync(() => stockage.lire('acces')),
      isNull,
      reason: 'jamais dans SQLite',
    );
    await fermer(tester, stockage);
  });

  testWidgets('mot de passe oublié : l\'organisatrice est prévenue', (
    tester,
  ) async {
    final stockage = await preparer(tester, identifie: false);
    String? demande;
    final serveur = MockClient((r) async {
      if (r.url.path == '/connexion/oubli') {
        demande = (jsonDecode(r.body) as Map)['email'] as String;
        return http.Response(jsonEncode({'message': 'ok'}), 200);
      }
      return http.Response('{}', 503);
    });
    await lancer(tester, stockage, coffre: CoffreMemoire(), client: serveur);
    await tester.enterText(find.byKey(const Key('email')), 'Koffi@Example.com');
    await tester.tap(find.byKey(const Key('mot-de-passe-oublie')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('envoyer-demande')));
    await attendre(tester);
    expect(find.byKey(const Key('demande-envoyee')), findsOneWidget);
    expect(demande, 'koffi@example.com');
    await fermer(tester, stockage);
  });

  testWidgets('mot de passe provisoire : à changer avant tout', (tester) async {
    final stockage = await preparer(tester);
    await lancer(
      tester,
      stockage,
      coffre: CoffreMemoire({
        ...coffreConnecte().valeurs,
        'doit_changer': 'oui',
      }),
    );
    expect(find.text('Choisissez votre mot de passe'), findsOneWidget);
    expect(find.byKey(const Key('bandeau')), findsNothing);
    await fermer(tester, stockage);
  });

  testWidgets(
    'tontine pas encore lancée : inscrire un participant hors ligne',
    (tester) async {
      final stockage = await preparer(tester, phase: 'CREEE');
      await lancer(tester, stockage);
      expect(find.text('Inscriptions'), findsOneWidget); // onglet renommé
      expect(find.byKey(const Key('inscrits')), findsOneWidget);
      expect(
        find.text('3/3'),
        findsOneWidget,
      ); // déjà complète dans ce jeu d'essai
      expect(find.text('Tontine complète'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('inscrire-accueil')))
            .onPressed,
        isNull,
        reason: 'plus de place : bouton désactivé',
      );
      await fermer(tester, stockage);
    },
  );

  testWidgets('inscription : identité, règlement lu, signature', (
    tester,
  ) async {
    final stockage = await preparer(tester, phase: 'CREEE');
    await tester.runAsync(() async {
      final t = (await stockage.tontine('femmes-zogbo'))!;
      t['nb_membres'] = 5;
      await stockage.garderTontine(t);
    });
    await lancer(tester, stockage);
    expect(find.text('2 place(s) restante(s)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('inscrire-accueil')));
    await tester.pumpAndSettle();

    // 1. identité : le NPI doit avoir 10 chiffres
    await tester.enterText(find.byKey(const Key('ins-prenom')), 'Mariam');
    await tester.enterText(find.byKey(const Key('ins-nom')), 'Dossou');
    await tester.enterText(find.byKey(const Key('ins-age')), '27');
    await tester.enterText(
      find.byKey(const Key('ins-telephone')),
      '0197 55 44 33',
    );
    await tester.enterText(find.byKey(const Key('ins-npi')), '12345');
    await tester.enterText(find.byKey(const Key('ins-quartier')), 'Zogbo');
    await tester.enterText(
      find.byKey(const Key('ins-profession')),
      'Revendeuse',
    );
    await tester.tap(find.byKey(const Key('ins-suivant-1')));
    await tester.pumpAndSettle();
    expect(find.text('Le NPI a 10 chiffres'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ins-npi')), '1234567890');
    await tester.tap(find.byKey(const Key('ins-suivant-1')));
    await tester.pumpAndSettle();

    // 2. règlement : on ne peut accepter qu'après l'avoir fait défiler jusqu'au bout
    expect(find.text('Règlement intérieur'), findsOneWidget);
    expect(
      tester
          .widget<CheckboxListTile>(find.byKey(const Key('accepter-reglement')))
          .onChanged,
      isNull,
    );
    await tester.fling(
      find.byKey(const Key('texte-reglement')),
      const Offset(0, -3000),
      3000,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('accepter-reglement')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ins-suivant-2')));
    await tester.pumpAndSettle();

    // 3. signature : un petit point ne suffit pas, un vrai trait oui
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('valider-inscription')))
          .onPressed,
      isNull,
    );
    final feuille = tester.getCenter(
      find.byKey(const Key('feuille-signature')),
    );
    final geste = await tester.startGesture(feuille - const Offset(120, 0));
    for (var i = 1; i <= 12; i++) {
      await geste.moveBy(Offset(20, i.isEven ? -15 : 15));
    }
    await geste.up();
    await tester.pump();
    await tester.tap(find.byKey(const Key('valider-inscription')));
    await attendre(tester, 800);
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );

    expect(find.text('4/5'), findsOneWidget);
    expect(find.text('Mariam Dossou'), findsWidgets);
    final m = (await tester.runAsync(stockage.modificationsEnAttente))!.single;
    expect(
      (
        m.inscription,
        m.prenom,
        m.nom,
        m.age,
        m.telephone,
        m.npi,
        m.quartier,
        m.profession,
      ),
      (
        true,
        'Mariam',
        'Dossou',
        27,
        '0197554433',
        '1234567890',
        'Zogbo',
        'Revendeuse',
      ),
    );
    final e = (await tester.runAsync(stockage.engagementsEnAttente))!.single;
    expect(e.membre, m.membre);
    expect(e.reglementEmpreinte, hasLength(64));
    expect(
      e.signaturePng.length,
      greaterThan(100),
      reason: 'image PNG de la signature',
    );
    await fermer(tester, stockage);
  });

  testWidgets(
    'paramètres : pas d\'adresse, thème sombre, profil, signalement, déconnexion',
    (tester) async {
      final stockage = await preparer(tester);
      final coffre = coffreConnecte();
      await lancer(tester, stockage, coffre: coffre);
      await tester.tap(find.byKey(const Key('parametres')));
      await tester.pumpAndSettle();
      expect(find.text('Mon compte'), findsOneWidget);
      expect(
        find.textContaining('https'),
        findsNothing,
        reason: 'le collecteur ne voit pas l\'adresse du service',
      );

      await tester.tap(find.byKey(const Key('reglage-theme')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sombre'));
      await attendre(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        find.text('Sombre'),
        findsOneWidget,
        reason: 'valeur affichée dans la liste',
      );
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);

      await tester.tap(find.byKey(const Key('modifier-profil')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('profil-prenom')), 'Koffi');
      await tester.enterText(find.byKey(const Key('profil-nom')), 'Agbo');
      await tester.tap(find.byKey(const Key('enregistrer-profil')));
      await attendre(tester);
      await tester.pumpAndSettle();
      expect(find.text('Koffi Agbo'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('signaler-conflit')),
        200,
      );
      await tester.tap(find.byKey(const Key('signaler-conflit')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('signalement-message')),
        'Deux numéros pour Awa',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('envoyer-signalement')));
      await attendre(tester, 600);
      final s = (await tester.runAsync(stockage.signalementsEnAttente))!.single;
      expect(
        (s.message, s.collecteur, s.tontine),
        ('Deux numéros pour Awa', 'koffi', 'femmes-zogbo'),
      );
      expect(await tester.runAsync(() => stockage.lire('theme')), 'sombre');

      // déconnexion : jetons effacés, retour à la connexion, la saisie en attente reste
      await tester.scrollUntilVisible(
        find.byKey(const Key('se-deconnecter')),
        200,
      );
      await tester.tap(find.byKey(const Key('se-deconnecter')));
      await tester.pumpAndSettle();
      expect(find.textContaining('pas encore envoyée'), findsOneWidget);
      await tester.tap(find.byKey(const Key('confirmer-deconnexion')));
      await attendre(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('se-connecter')), findsOneWidget);
      expect(coffre.valeurs, isEmpty);
      expect(
        await tester.runAsync(stockage.signalementsEnAttente),
        hasLength(1),
      );
      await fermer(tester, stockage);
    },
  );
}
