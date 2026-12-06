// Portail membre sur la VRAIE application : vraie fenêtre Linux, HTTPS vers la
// grappe Docker, abonnement MQTT réel (TLS, compte du membre).
//
//   cd code && docker compose up -d && python3 scripts/demo_j2.py
//   cd app_flutter && flutter test integration_test/portail_membre_test.dart -d linux
//
// Awa (2ᵉ membre de la démo) active son compte avec son téléphone et son NPI,
// voit sa tontine, puis reçoit EN DIRECT la notification d'une cotisation que
// le collecteur enregistre pour elle, et le bénéficiaire du tour 1 (retenu).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/api.dart';
import 'package:tontinet/coffre.dart';
import 'package:tontinet/main.dart';
import 'package:tontinet/stockage.dart';
import 'package:tontinet/theme.dart';

const telephone = '+229 01 97 00 00 01';
const npi = '2026000001';

Future<void> patienter(WidgetTester tester, num s) async {
  final fin = DateTime.now().add(Duration(milliseconds: (s * 1000).round()));
  while (DateTime.now().isBefore(fin)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> attendreTexte(WidgetTester tester, String texte) async {
  final fin = DateTime.now().add(const Duration(seconds: 30));
  while (find.textContaining(texte).evaluate().isEmpty) {
    if (DateTime.now().isAfter(fin)) {
      final vus = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>()
          .join(' | ');
      fail('« $texte » jamais affiché. À l\'écran : $vus');
    }
    await patienter(tester, 0.3);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('portail membre : activation et notification en direct', (
    tester,
  ) async {
    final ac = File('assets/ca.crt').readAsBytesSync();
    final dossier = Directory.systemTemp.createTempSync('portail-membre');
    sqfliteFfiInit();
    final coffre = CoffreMemoire();
    final stockage = (await tester.runAsync(
      () async => Stockage.ouvrir(
        databaseFactoryFfi,
        p.join(dossier.path, 'tontinet.db'),
        cle: await cleDeLaBase(coffre),
      ),
    ))!;
    await tester.pumpWidget(
      ApplicationTontiNet(stockage: stockage, certificatAc: ac, coffre: coffre),
    );
    await patienter(tester, 1);

    await tester.tap(find.byKey(const Key('espace-membre')));
    await patienter(tester, 1);
    await tester.tap(find.text('Première fois'));
    await patienter(tester, 0.5);
    await tester.enterText(
      find.byKey(const Key('membre-telephone')),
      telephone,
    );
    await tester.enterText(find.byKey(const Key('membre-npi')), npi);
    for (final cle in ['membre-mot-de-passe', 'membre-confirmation']) {
      await tester.enterText(
        find.descendant(
          of: find.byKey(Key(cle)),
          matching: find.byType(TextField),
        ),
        'Awa-2026!',
      );
    }
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('membre-valider')));
    await tester.tap(find.byKey(const Key('membre-valider')));
    await attendreTexte(tester, 'Femmes de Zogbo');
    await attendreTexte(tester, 'Vous recevez ${francs(20000)} au tour 2');
    debugPrint('[membre] compte activé, tontine affichée');

    // Abonnement MQTT réel : l'icône passe à « notifications actives ».
    final fin = DateTime.now().add(const Duration(seconds: 15));
    while ((tester.widget(
          find.byKey(const Key('etat-notifications')),
        ) as Icon).icon !=
        Icons.notifications_active_rounded) {
      if (DateTime.now().isAfter(fin)) fail('abonnement MQTT non établi');
      await patienter(tester, 0.3);
    }
    debugPrint('[membre] abonné en MQTT');

    // Le bénéficiaire du tour 1 est un message RETENU : reçu dès l'abonnement.
    await attendreTexte(tester, 'Cagnotte du tour 1 versée');

    // Le collecteur (ici l'organisatrice) enregistre la cotisation d'Awa au tour 2.
    final id = 'integration-${DateTime.now().millisecondsSinceEpoch}';
    await tester.runAsync(() async {
      final r = await clientHttps(ac).put(
        Uri.parse('https://localhost:8443/cotisations/$id'),
        headers: {
          'X-Cle-Organisatrice': 'organisatrice-labo',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'tontine': 'femmes-zogbo',
          'tour': 2,
          'membre': 'awa',
          'montant': 2000,
          'collecteur': 'koffi@gmail.com',
        }),
      );
      expect(r.statusCode, 200, reason: r.body);
    });
    await attendreTexte(tester, 'Cotisation enregistrée');
    debugPrint('[membre] notification reçue en direct');
    await attendreTexte(tester, 'Vous avez payé ce tour');

    final notes = (await tester.runAsync(stockage.notifications))!;
    expect(notes.where((n) => n['id_evenement'] == 'cotisation-$id').length, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(stockage.fermer);
    dossier.deleteSync(recursive: true);
  });
}
