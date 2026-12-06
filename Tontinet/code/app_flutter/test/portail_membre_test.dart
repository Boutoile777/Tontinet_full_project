// Portail membre : choix de l'espace, activation (téléphone + NPI), tontines,
// notifications MQTT (simulées) dédupliquées par id_evenement.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/coffre.dart';
import 'package:tontinet/main.dart';
import 'package:tontinet/membre.dart';
import 'package:tontinet/stockage.dart';

class RecepteurFactice implements Recepteur {
  void Function(String, Map<String, Object?>)? surMessage;
  List<String> sujets = [];
  String? utilisateur;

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
    this.utilisateur = utilisateur;
    this.sujets = sujets;
    this.surMessage = surMessage;
    surEtat(true);
  }

  @override
  Future<void> fermer() async {}
}

final moi = {
  'telephone': '*********0000',
  'tontines': [
    {
      'id': 'femmes-zogbo',
      'nom': 'Femmes de Zogbo',
      'montant': 2000,
      'nb_membres': 3,
      'frequence': 'HEBDOMADAIRE',
      'phase': 'LANCEE',
      'membre': 'awa',
      'mon_nom': 'Awa Hounkpatin',
      'mon_tour': 3,
      'tour_courant': 2,
      'payes_tour_courant': 1,
      'solde_tour_courant': 2000,
      'mes_infos': {
        'prenom': 'Awa',
        'nom': 'Hounkpatin',
        'quartier': 'Zogbo',
        'profession': 'Couturière',
        'age': 34,
        'telephone': '******0000',
        'npi': '******7890',
      },
      'tours': [
        {
          'numero': 1,
          'etat': 'VERSE',
          'beneficiaire': 'rachida',
          'beneficiaire_nom': 'Rachida Sossou',
          'j_ai_paye': true,
        },
        {
          'numero': 2,
          'etat': 'OUVERT',
          'beneficiaire': 'fatou',
          'beneficiaire_nom': 'Fatou Dossou',
          'j_ai_paye': false,
        },
        {
          'numero': 3,
          'etat': 'OUVERT',
          'beneficiaire': 'awa',
          'beneficiaire_nom': 'Awa Hounkpatin',
          'j_ai_paye': false,
        },
      ],
      'cotisations': [
        {
          'id': 'c1',
          'tour': 1,
          'montant': 2000,
          'cree_le': '',
          'collecteur': 'Koffi Agbo',
        },
      ],
      'sujets': [
        'tontinet/femmes-zogbo/membres/awa',
        'tontinet/femmes-zogbo/tours/+/beneficiaire',
      ],
    },
  ],
  'mqtt': {
    'utilisateur': 'membre-0197000000',
    'mot_de_passe': 'secret',
    'port': 8883,
    'sujets': [
      'tontinet/femmes-zogbo/membres/awa',
      'tontinet/femmes-zogbo/tours/+/beneficiaire',
    ],
  },
};

Future<void> attendre(WidgetTester tester, [int ms = 400]) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets(
    'premier lancement : choisir l\'espace, activer, recevoir une notification',
    (tester) async {
      sqfliteFfiInit();
      final stockage = (await tester.runAsync(
        () =>
            Stockage.ouvrir(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
      ))!;
      final coffre = CoffreMemoire();
      final recepteur = RecepteurFactice();
      final appels = <String>[];
      final serveur = MockClient((r) async {
        appels.add('${r.method} ${r.url.path}');
        if (r.url.path == '/membres/activation') {
          final corps = jsonDecode(r.body) as Map;
          if (corps['npi'] != '1234567890') {
            return http.Response(
              jsonEncode({'detail': 'téléphone ou NPI incorrect'}),
              401,
            );
          }
          return http.Response(
            jsonEncode({
              'acces': 'A',
              'rafraichissement': 'R',
              'expire_dans': 900,
            }),
            200,
          );
        }
        if (r.url.path == '/membre/moi') {
          expect(r.headers['Authorization'], 'Bearer A');
          return http.Response.bytes(
            utf8.encode(jsonEncode(moi)),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (r.url.path == '/deconnexion') {
          return http.Response('{"ok": true}', 200);
        }
        return http.Response('inattendu', 500);
      });
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ApplicationTontiNet(
          stockage: stockage,
          certificatAc: File('assets/ca.crt').readAsBytesSync(),
          coffre: coffre,
          client: serveur,
          recepteur: recepteur,
        ),
      );
      await attendre(tester);

      // Choix de l'espace
      expect(find.text('Choisissez votre espace.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('espace-membre')));
      await attendre(tester);
      expect(find.text('Espace membre'), findsOneWidget);

      // Activation : NPI faux, puis bon
      await tester.tap(find.text('Première fois'));
      await tester.pump();
      Future<void> saisir(String cle, String v) async {
        final champ = find.byKey(Key(cle));
        final texte = find.descendant(
          of: champ,
          matching: find.byType(TextField),
        );
        await tester.enterText(texte.evaluate().isEmpty ? champ : texte, v);
      }

      await saisir('membre-telephone', '01 97 00 00 00');
      await saisir('membre-npi', '9999999999');
      await saisir('membre-mot-de-passe', 'Awa-2026!');
      await saisir('membre-confirmation', 'Awa-2026!');
      await tester.pump();
      await tester.tap(find.byKey(const Key('membre-valider')));
      await attendre(tester);
      debugPrint(
        'ECRAN: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data).join(' | ')}',
      );
      expect(find.textContaining('Téléphone ou NPI incorrect'), findsOneWidget);
      await saisir('membre-npi', '1234567890');
      await tester.pump();
      await tester.tap(find.byKey(const Key('membre-valider')));
      await attendre(tester);
      await attendre(tester);

      // Accueil : tontine, tour en cours, ma cotisation, mon tour
      expect(find.text('Bonjour, Awa'), findsOneWidget);
      expect(find.text('Femmes de Zogbo'), findsOneWidget);
      expect(find.text('Tour 2 sur 3'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('En attente'), findsOneWidget);
      expect(find.textContaining('au tour 3'), findsOneWidget);
      expect(find.text('Au prochain tour'), findsOneWidget);
      expect(
        coffre.valeurs['membre_rafraichissement'],
        'R',
        reason: 'jetons dans le coffre',
      );
      expect(recepteur.utilisateur, 'membre-0197000000');
      expect(recepteur.sujets, contains('tontinet/femmes-zogbo/membres/awa'));

      // Mes tours : la frise et les reçus
      await tester.tap(find.text('Mes tours'));
      await attendre(tester);
      expect(find.byKey(const Key('tour-femmes-zogbo-1')), findsOneWidget);
      expect(find.textContaining('Fatou Dossou'), findsOneWidget);
      expect(find.text('Vous'), findsOneWidget);
      expect(find.text('Mes reçus'.toUpperCase()), findsOneWidget);
      await tester.tap(find.text('Accueil'));
      await attendre(tester);

      // Une notification livrée deux fois (QoS 1) : gardée une seule fois
      final msg = {
        'type': 'cotisation_enregistree',
        'id_evenement': 'cotisation-c2',
        'tontine': 'femmes-zogbo',
        'tour': 2,
        'membre': 'awa',
        'montant': 2000,
      };
      Future<void> recevoir(String sujet, Map<String, Object?> m) =>
          tester.runAsync(() async {
            recepteur.surMessage!(sujet, m);
            await Future<void>.delayed(const Duration(milliseconds: 300));
          });
      await recevoir('tontinet/femmes-zogbo/membres/awa', msg);
      await recevoir('tontinet/femmes-zogbo/membres/awa', msg);
      await attendre(tester);
      expect(
        find.descendant(
          of: find.byKey(const Key('notification-recue')),
          matching: find.text('Cotisation enregistrée'),
        ),
        findsOneWidget,
        reason: 'bandeau',
      );
      expect((await tester.runAsync(stockage.notifications))!.length, 1);

      // Les trois autres genres : mon tour, fiche modifiée, versement
      await recevoir('tontinet/femmes-zogbo/membres/awa/mon-tour', {
        'type': 'votre_tour',
        'id_evenement': 'tour-femmes-zogbo-3',
        'tontine': 'femmes-zogbo',
        'tour': 3,
        'beneficiaire': 'awa',
        'montant': 6000,
      });
      await recevoir('tontinet/femmes-zogbo/membres/awa', {
        'type': 'fiche_modifiee',
        'id_evenement': 'fiche-1',
        'tontine': 'femmes-zogbo',
        'membre': 'awa',
        'champs': ['téléphone', 'quartier'],
        'par': 'Koffi Agbo',
      });
      await recevoir('tontinet/femmes-zogbo/tours/1/beneficiaire', {
        'type': 'beneficiaire_designe',
        'id_evenement': 'versement-femmes-zogbo-1',
        'tontine': 'femmes-zogbo',
        'tour': 1,
        'beneficiaire': 'rachida',
        'montant': 6000,
      });
      await attendre(tester);
      expect(find.text('4'), findsOneWidget, reason: 'pastille non lues');

      await tester.tap(find.text('Notifications').last);
      await attendre(tester);
      expect(find.byKey(const Key('liste-notifications')), findsOneWidget);
      expect(find.text('C\'est votre tour !'), findsOneWidget);
      expect(find.text('Votre fiche a été modifiée'), findsOneWidget);
      expect(
        find.textContaining('Téléphone et quartier modifiés par Koffi Agbo'),
        findsOneWidget,
      );
      expect(find.text('Cagnotte du tour 1 versée'), findsOneWidget);
      // Filtre « Ma fiche » : seule la fiche reste
      await tester.ensureVisible(find.text('Ma fiche'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ma fiche'));
      await attendre(tester);
      Finder dansListe(String t) => find.descendant(
        of: find.byKey(const Key('liste-notifications')),
        matching: find.text(t),
      );
      expect(dansListe('Cotisation enregistrée'), findsNothing);
      expect(dansListe('Votre fiche a été modifiée'), findsOneWidget);

      // Profil : fiche masquée, puis déconnexion (notifications effacées)
      await tester.tap(find.text('Profil'));
      await attendre(tester);
      expect(find.text('Awa Hounkpatin'), findsOneWidget);
      expect(find.text('******7890'), findsOneWidget);
      expect(find.text('Couturière'), findsOneWidget);
      // Mêmes réglages d'affichage que le collecteur
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('choix-gras')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('reglage-theme')), findsOneWidget);
      expect(find.byKey(const Key('reglage-taille')), findsOneWidget);
      await tester.tap(find.byKey(const Key('choix-gras')));
      await attendre(tester);
      expect(await tester.runAsync(() => stockage.lire('texte_gras')), 'oui');
      await tester.scrollUntilVisible(
        find.byKey(const Key('membre-deconnexion')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .clearSnackBars(); // les bandeaux de notification couvrent le bas
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('membre-deconnexion')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmer-deconnexion-membre')));
      await attendre(tester);
      expect(find.text('Espace membre'), findsOneWidget);
      expect((await tester.runAsync(stockage.notifications))!, isEmpty);
      expect(coffre.valeurs.containsKey('membre_acces'), isFalse);
      expect(appels, contains('POST /deconnexion'));

      // Retour au choix de l'espace
      await tester.tap(find.byKey(const Key('changer-espace')));
      await attendre(tester);
      expect(find.text('Espace collecteur'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(stockage.fermer);
    },
  );
}
