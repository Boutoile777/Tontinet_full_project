// Liste de contrôle « mode avion » (jalons J3/J4) jouée sur la VRAIE application :
// vraie fenêtre Linux, vraie base chiffrée, HTTPS vers la vraie grappe Docker.
// Le « mode avion » et les pannes sont provoqués avec docker compose.
//
// Préparation (dossier code/) :
//   docker compose up -d && python3 scripts/demo_j2.py      (femmes-zogbo, tour 2 ouvert)
//
// Puis, dans app_flutter/ (DOSSIER : où garder la base entre deux passages) :
//   flutter test integration_test/mode_avion_test.dart -d linux \
//     --dart-define=PHASE=abd --dart-define=DOSSIER=/tmp/essai-j3
//   flutter test ... --dart-define=PHASE=c1 ...   (l'application est tuée : « échec » attendu)
//   flutter test ... --dart-define=PHASE=c2 ...
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/api.dart';
import 'package:tontinet/coffre.dart';
import 'package:tontinet/main.dart';
import 'package:tontinet/modeles.dart';
import 'package:tontinet/stockage.dart';

const phase = String.fromEnvironment('PHASE', defaultValue: 'abd');
const dossier = String.fromEnvironment(
  'DOSSIER',
  defaultValue: '/tmp/essai-j3',
);
const tontine = 'femmes-zogbo';
const email = 'temoin.j3@example.com';
const motDePasse = 'Temoin-J3-2026';
const cleOrganisatrice = 'organisatrice-labo';

/// Le coffre de l'essai est un fichier : il survit à la mort du processus
/// (comme le trousseau du système) sans toucher à la session réelle de koffi.
class CoffreFichier implements Coffre {
  final _f = File(p.join(dossier, 'coffre.json'));
  Map<String, dynamic> get _v => _f.existsSync()
      ? jsonDecode(_f.readAsStringSync()) as Map<String, dynamic>
      : {};
  @override
  Future<String?> lire(String cle) async => _v[cle] as String?;
  @override
  Future<void> ecrire(String cle, String valeur) async =>
      _f.writeAsStringSync(jsonEncode({..._v, cle: valeur}));
  @override
  Future<void> effacer(String cle) async =>
      _f.writeAsStringSync(jsonEncode({..._v}..remove(cle)));
}

final ac = File('assets/ca.crt').readAsBytesSync();
final http.Client serveur = clientHttps(ac);

/// Vrai client HTTPS de l'application. En phase c1 seulement, dès que le
/// serveur a répondu à un `PUT /cotisations/…`, le processus est tué (SIGKILL)
/// AVANT que l'application lise la réponse et marque la cotisation : c'est la
/// panne « entre l'accusé du serveur et la mise à jour locale ».
class ClientTueur extends http.BaseClient {
  final _vrai = clientHttps(ac);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest requete) async {
    final reponse = await _vrai.send(requete);
    if (phase == 'c1' &&
        requete.method == 'PUT' &&
        requete.url.path.startsWith('/cotisations/')) {
      final corps = await reponse.stream.bytesToString();
      journal(
        'c) le serveur a répondu ${reponse.statusCode} $corps ; '
        'l\'application est tuée (SIGKILL) avant de lire cette réponse',
      );
      Process.killPid(pid, ProcessSignal.sigkill);
      await Future<void>.delayed(const Duration(days: 1));
    }
    return reponse;
  }
}

/// Lecture côté serveur, directement sur r1 (Nginx peut être coupé).
Future<dynamic> lireServeur(String chemin) async {
  final r = await serveur.get(
    Uri.parse('https://localhost:8001$chemin'),
    headers: {'X-Cle-Organisatrice': cleOrganisatrice},
  );
  expect(r.statusCode, 200, reason: r.body);
  return jsonDecode(utf8.decode(r.bodyBytes));
}

Future<int> tourCourant() async =>
    (await lireServeur('/tontines/$tontine'))['tour_courant'] as int;

Future<int> soldeServeur(int tour) async =>
    (await lireServeur('/tontines/$tontine/tours/$tour'))['solde'] as int;

Future<List<String>> idsServeur() async => [
  for (final c in await lireServeur('/tontines/$tontine/cotisations') as List)
    c['id'] as String,
];

Future<void> docker(List<String> args) async {
  final r = await Process.run('docker', [
    'compose',
    ...args,
  ], workingDirectory: '..');
  debugPrint(
    '[docker compose ${args.join(' ')}] ${r.exitCode} ${r.stderr}'.trim(),
  );
}

void journal(String ligne) {
  debugPrint('[J3] $ligne');
  File(p.join(dossier, 'constats.txt')).writeAsStringSync(
    '${DateTime.now().toIso8601String()}  $ligne\n',
    mode: FileMode.append,
  );
}

late Stockage stockage;

/// File d'envoi telle qu'au démarrage, avant la première synchronisation.
List<Cotisation> attenteAuDemarrage = [];
List<String> idsAuDemarrage = [];

Future<void> ouvrirApplication(WidgetTester tester) async {
  sqfliteFfiInit();
  stockage = (await tester.runAsync(
    () async => Stockage.ouvrir(
      databaseFactoryFfi,
      p.join(dossier, 'tontinet.db'),
      cle: await cleDeLaBase(CoffreFichier()),
    ),
  ))!;
  await tester.runAsync(() => stockage.ecrire('portail', 'collecteur'));
  attenteAuDemarrage = (await tester.runAsync(stockage.enAttente))!;
  idsAuDemarrage = (await tester.runAsync(idsServeur))!;
  await tester.pumpWidget(
    ApplicationTontiNet(
      stockage: stockage,
      certificatAc: ac,
      coffre: CoffreFichier(),
      client: ClientTueur(),
    ),
  );
  await patienter(tester, 2);
}

/// Laisse tourner l'application (réseau, minuteurs) pendant [s] secondes.
Future<void> patienter(WidgetTester tester, num s) async {
  final fin = DateTime.now().add(Duration(milliseconds: (s * 1000).round()));
  while (DateTime.now().isBefore(fin)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> attendreQue(
  WidgetTester tester,
  Future<bool> Function() condition, {
  int secondes = 90,
  required String quoi,
}) async {
  final fin = DateTime.now().add(Duration(seconds: secondes));
  while (!(await tester.runAsync(condition))!) {
    if (DateTime.now().isAfter(fin)) {
      final textes = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>()
          .take(40)
          .join(' | ');
      fail('délai dépassé : $quoi\nÀ l\'écran : $textes');
    }
    await patienter(tester, 0.5);
  }
}

Future<List<Cotisation>> locales() async =>
    (await tester0.runAsync(stockage.toutes))!;
late WidgetTester tester0;

/// Saisie en 2 gestes : toucher le membre, confirmer, puis fermer le reçu.
Future<String> encaisser(WidgetTester tester, String nom) async {
  final cible = find.text(nom);
  await tester.scrollUntilVisible(
    cible,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(cible);
  await patienter(tester, 1);
  await tester.tap(find.byKey(const Key('confirmer')));
  await patienter(tester, 1);
  final code = (tester.widget(find.byKey(const Key('code-recu'))) as Text).data;
  await tester.tap(find.byKey(const Key('terminer')));
  await patienter(tester, 1);
  return code ?? '';
}

/// Noms des membres qui n'ont pas encore payé le tour courant (côté serveur).
Future<List<String>> aEncaisser(int tour) async {
  final t = await lireServeur('/tontines/$tontine');
  final payes = {
    for (final c in await lireServeur('/tontines/$tontine/cotisations') as List)
      if (c['tour'] == tour) c['membre'],
  };
  return [
    for (final m in t['membres'] as List)
      if (!payes.contains(m['membre'])) nomComplet((m as Map).cast()),
  ]..sort();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mode avion — phase $phase', (tester) async {
    tester0 = tester;
    if (phase == 'abd') {
      // Départ propre : base et coffre de l'essai, compte du collecteur témoin.
      Directory(dossier)
        ..createSync(recursive: true)
        ..listSync().forEach((f) => f.deleteSync(recursive: true));
      await tester.runAsync(() async {
        final org = {
          'X-Cle-Organisatrice': cleOrganisatrice,
          'Content-Type': 'application/json',
        };
        final r = await serveur.put(
          Uri.parse('https://localhost:8443/collecteurs/$email'),
          headers: org,
          body: jsonEncode({
            'nom': 'Témoin J3',
            'tontines': [tontine],
            'mot_de_passe': 'provisoire-1',
          }),
        );
        expect(r.statusCode, 200, reason: r.body);
        // Le témoin a déjà choisi son mot de passe (l'écran est couvert par les tests de widgets).
        final api = Api('https://localhost:8443', serveur);
        final j = await api.connexion(email, 'provisoire-1');
        api.acces = j['acces'] as String;
        await api.changerMotDePasse('provisoire-1', motDePasse);
      });
    }

    await ouvrirApplication(tester);
    final tour = (await tester.runAsync(tourCourant))!;

    if (phase == 'abd') {
      // Connexion dans la vraie fenêtre.
      await tester.enterText(find.byKey(const Key('email')), email);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('mot-de-passe')),
          matching: find.byType(TextField),
        ),
        motDePasse,
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('se-connecter')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('se-connecter')));
      await attendreQue(
        tester,
        () async => find.text('Femmes de Zogbo').evaluate().isNotEmpty,
        quoi: 'tontine chargée',
      );
      final membres = (await tester.runAsync(() => aEncaisser(tour)))!;
      journal('connecté ; tour $tour ; ${membres.length} membres à encaisser');

      // ---------------------------------------------------------------- a
      final soldeA = (await tester.runAsync(() => soldeServeur(tour)))!;
      await tester.runAsync(() => docker(['stop', 'nginx'])); // mode avion
      await patienter(tester, 1);
      final codes = <String>[];
      for (final nom in membres.take(3)) {
        codes.add(await encaisser(tester, nom));
      }
      await patienter(tester, 3);
      final attente = (await tester.runAsync(stockage.nombreEnAttente))!;
      final bandeau = find.textContaining('3 en attente').evaluate().isNotEmpty;
      journal(
        'a) hors ligne : 3 saisies (reçus ${codes.join(', ')}) ; $attente en attente ; '
        'bandeau « 3 en attente » ${bandeau ? 'affiché' : 'ABSENT'} ; solde serveur $soldeA F',
      );
      expect(attente, 3);

      await tester.runAsync(
        () => docker(['start', 'nginx']),
      ); // fin du mode avion
      await attendreQue(
        tester,
        () async => await stockage.nombreEnAttente() == 0,
        quoi: 'envoi des 3 cotisations',
      );
      final soldeA2 = (await tester.runAsync(() => soldeServeur(tour)))!;
      final ordreLocal = [for (final c in (await locales())) c.id];
      final ids = (await tester.runAsync(idsServeur))!;
      journal(
        'a) réseau revenu : 0 en attente, envoi automatique (recul) ; '
        'solde serveur $soldeA → $soldeA2 F (+${soldeA2 - soldeA}) ; '
        '${ordreLocal.where(ids.contains).length}/3 identifiants présents au serveur',
      );
      expect(soldeA2 - soldeA, 6000);

      // ---------------------------------------------------------------- b
      final soldeB = soldeA2;
      await tester.runAsync(() => docker(['stop', 'nginx']));
      for (final nom in membres.skip(3).take(3)) {
        await encaisser(tester, nom);
      }
      // Les répliques ne répondent plus (gelées) : l'envoi reste suspendu…
      await tester.runAsync(() => docker(['pause', 'r1', 'r2', 'r3']));
      await tester.runAsync(() => docker(['start', 'nginx']));
      await tester.tap(find.text('Journal'));
      await patienter(tester, 1);
      await tester.tap(find.byKey(const Key('envoyer')));
      await patienter(tester, 2);
      // … et on coupe le serveur en pleine synchronisation (arrêt brutal).
      await tester.runAsync(() => docker(['kill', 'nginx']));
      await patienter(tester, 6);
      final pendant = (await tester.runAsync(stockage.nombreEnAttente))!;
      final rebours = find.textContaining('essai dans').evaluate().isNotEmpty;
      journal(
        'b) serveur coupé pendant l\'envoi : $pendant en attente, '
        'compte à rebours ${rebours ? 'affiché' : 'non affiché'}',
      );
      expect(pendant, greaterThan(0));
      await tester.runAsync(() => docker(['unpause', 'r1', 'r2', 'r3']));
      await tester.runAsync(() => docker(['start', 'nginx']));
      await attendreQue(
        tester,
        () async => await stockage.nombreEnAttente() == 0,
        quoi: 'reprise après la panne',
      );
      final soldeB2 = (await tester.runAsync(() => soldeServeur(tour)))!;
      final renvois = (await locales()).where((c) => c.doublon).length;
      journal(
        'b) relance : reprise automatique, 0 en attente ; '
        'solde serveur $soldeB → $soldeB2 F (+${soldeB2 - soldeB}) ; '
        '$renvois renvoi(s) reconnu(s) par le serveur',
      );
      expect(soldeB2 - soldeB, 6000);

      // ---------------------------------------------------------------- d
      final local = (await locales()).where((c) => c.tour == tour).length;
      final ids2 = (await tester.runAsync(idsServeur))!;
      final presents = (await locales())
          .where((c) => ids2.contains(c.id))
          .length;
      journal(
        'd) $local saisies sur le téléphone, $presents au serveur, '
        'chacune une seule fois (G-Set) ; solde final $soldeB2 F',
      );
      expect(presents, 6);
      expect(ids2.toSet().length, ids2.length);
    }

    if (phase == 'c1') {
      final soldeC = (await tester.runAsync(() => soldeServeur(tour)))!;
      File(p.join(dossier, 'solde_c.txt')).writeAsStringSync('$tour:$soldeC');
      final nom = (await tester.runAsync(() => aEncaisser(tour)))!.first;
      journal('c) solde serveur $soldeC F ; encaissement de $nom');
      await encaisser(
        tester,
        nom,
      ); // l'envoi part ; ClientTueur tue le processus
      await patienter(tester, 10);
      fail('le processus aurait dû être tué');
    }

    if (phase == 'c2') {
      final lu = File(p.join(dossier, 'solde_c.txt'))
          .readAsStringSync()
          .split(':');
      final tourC = int.parse(
        lu[0],
      ); // le tour de la saisie, même si un autre a commencé depuis
      final soldeC = int.parse(lu[1]);
      final avant = attenteAuDemarrage.length;
      final dejaRecue = idsAuDemarrage.contains(
        attenteAuDemarrage.firstOrNull?.id,
      );
      journal(
        'c) redémarrage : $avant cotisation en attente sur le téléphone ; '
        'déjà reçue par le serveur : ${dejaRecue ? 'oui' : 'non'}',
      );
      await attendreQue(
        tester,
        () async => await stockage.nombreEnAttente() == 0,
        quoi: 'renvoi après redémarrage',
      );
      final derniere = (await locales()).firstWhere(
        (c) => c.id == attenteAuDemarrage.first.id,
      );
      final soldeC2 = (await tester.runAsync(() => soldeServeur(tourC)))!;
      journal(
        'c) renvoi même identifiant : ${derniere.etat.name}'
        '${derniere.doublon ? ' (doublon: true, renvoi reconnu)' : ''} ; '
        'solde serveur $soldeC → $soldeC2 F (+${soldeC2 - soldeC}) : comptée une seule fois',
      );
      expect(soldeC2 - soldeC, 2000);
    }

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(stockage.fermer);
  });
}
