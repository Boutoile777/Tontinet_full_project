/// Coffre des jetons de session (TP7).
///
/// Les jetons ne sont jamais écrits dans la base SQLite ni dans le code : ils
/// vont dans le stockage sécurisé du système (Keystore sur Android, Keychain sur
/// iOS, trousseau libsecret sur Linux), via `flutter_secure_storage`.
library;

import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Clé de chiffrement de la base locale (RG7 sur le téléphone).
///
/// Créée au premier lancement (32 octets du générateur sûr du système), puis
/// gardée dans le coffre : elle ne quitte jamais le stockage sécurisé, et la
/// déconnexion ne l'efface pas (les saisies en attente doivent rester lisibles).
Future<String> cleDeLaBase(Coffre coffre) async {
  const nom = 'cle_base_locale';
  final existante = await coffre.lire(nom);
  if (existante != null && existante.isNotEmpty) return existante;
  final alea = Random.secure();
  final cle = List.generate(
    32,
    (_) => alea.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  await coffre.ecrire(nom, cle);
  return cle;
}

abstract class Coffre {
  Future<String?> lire(String cle);
  Future<void> ecrire(String cle, String valeur);
  Future<void> effacer(String cle);
}

class CoffreSecurise implements Coffre {
  const CoffreSecurise();
  static const _systeme = FlutterSecureStorage();

  @override
  Future<String?> lire(String cle) => _systeme.read(key: cle);
  @override
  Future<void> ecrire(String cle, String valeur) =>
      _systeme.write(key: cle, value: valeur);
  @override
  Future<void> effacer(String cle) => _systeme.delete(key: cle);
}

/// Pour les tests.
class CoffreMemoire implements Coffre {
  CoffreMemoire([Map<String, String>? depart]) : valeurs = {...?depart};
  final Map<String, String> valeurs;

  @override
  Future<String?> lire(String cle) async => valeurs[cle];
  @override
  Future<void> ecrire(String cle, String valeur) async => valeurs[cle] = valeur;
  @override
  Future<void> effacer(String cle) async => valeurs.remove(cle);
}
