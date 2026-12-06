// RG7 sur le téléphone : la base locale est chiffrée (SQLite3 Multiple Ciphers).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tontinet/coffre.dart';
import 'package:tontinet/modeles.dart';
import 'package:tontinet/stockage.dart';

ModificationFiche fiche() => ModificationFiche(
  tontine: 'femmes-zogbo',
  membre: 'awa',
  nom: 'Hounkpatin',
  prenom: 'Awa',
  age: 34,
  telephone: '0197654321',
  npi: '1234567890',
  quartier: 'Zogbo',
  profession: 'Couturière',
  contexte: const {},
  auteur: 'koffi@gmail.com',
  inscription: true,
  creeLe: '2026-12-06T10:00:00',
);

void main() {
  sqfliteFfiInit();
  final fabrique = databaseFactoryFfiNoIsolate;
  late Directory dossier;
  late String chemin;

  setUp(() {
    dossier = Directory.systemTemp.createTempSync('tontinet-chiffrement');
    chemin = p.join(dossier.path, 'tontinet.db');
  });
  tearDown(() => dossier.deleteSync(recursive: true));

  test('le fichier ne contient ni le nom, ni le numéro, ni le NPI', () async {
    final s = await Stockage.ouvrir(fabrique, chemin, cle: 'a1b2' * 16);
    await s.ajouterModification(fiche());
    await s.fermer();

    final octets = File(chemin).readAsBytesSync();
    final texte = String.fromCharCodes(octets);
    expect(Stockage.estEnClair(chemin), isFalse);
    for (final secret in ['Hounkpatin', '0197654321', '1234567890']) {
      expect(texte.contains(secret), isFalse, reason: '$secret lisible');
    }

    // Même clé : tout est relu.
    final relue = await Stockage.ouvrir(fabrique, chemin, cle: 'a1b2' * 16);
    expect((await relue.modificationsEnAttente()).single.nom, 'Hounkpatin');
    await relue.fermer();
  });

  test('mauvaise clé : la base ne s\'ouvre pas', () async {
    final s = await Stockage.ouvrir(fabrique, chemin, cle: 'bonne-cle');
    await s.ajouterModification(fiche());
    await s.fermer();
    await expectLater(
      Stockage.ouvrir(fabrique, chemin, cle: 'mauvaise-cle'),
      throwsA(anything),
    );
  });

  test(
    'une base en clair (version précédente) est chiffrée sur place',
    () async {
      final ancienne = await Stockage.ouvrir(fabrique, chemin);
      await ancienne.ajouterModification(fiche());
      await ancienne.fermer();
      expect(Stockage.estEnClair(chemin), isTrue);

      final s = await Stockage.ouvrir(fabrique, chemin, cle: 'cle-2026');
      expect(Stockage.estEnClair(chemin), isFalse);
      expect((await s.modificationsEnAttente()).single.prenom, 'Awa');
      await s.fermer();
    },
  );

  test('la clé est créée une fois puis gardée dans le coffre', () async {
    final coffre = CoffreMemoire();
    final cle = await cleDeLaBase(coffre);
    expect(cle, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(await cleDeLaBase(coffre), cle);
    expect(await cleDeLaBase(CoffreMemoire()), isNot(cle));
  });
}
