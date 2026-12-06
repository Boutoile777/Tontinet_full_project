/// Base locale SQLite du téléphone (TP6, question 1).
///
/// Toute saisie est d'abord écrite ici : l'application fonctionne donc sans
/// réseau (RG2). Les tables `cotisation` et `modification` (fiches des membres)
/// servent aussi de files d'envoi : les lignes « en_attente » sont envoyées
/// dans l'ordre de saisie.
///
/// Les tontines dont le collecteur a la charge sont gardées en cache (membres,
/// montant, tour courant) pour pouvoir travailler hors connexion.
///
/// RG7 sur le téléphone : la base contient les noms, numéros et NPI des
/// membres. Elle est donc chiffrée en entier (SQLite3 Multiple Ciphers, choisi
/// dans `pubspec.yaml`) avec une clé aléatoire gardée dans le stockage sécurisé
/// du système (voir `cleDeLaBase` dans `coffre.dart`), jamais dans le fichier.
library;

import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

import 'modeles.dart';

class Stockage {
  Stockage._(this._db);

  final Database _db;

  /// Ouvre (ou crée) la base. [fabrique] vient de sqflite (Android) ou de
  /// sqflite_common_ffi (Linux, tests) ; [chemin] peut valoir
  /// `inMemoryDatabasePath` dans les tests.
  ///
  /// [cle] : clé de chiffrement de la base (RG7). Sans clé (tests en mémoire),
  /// la base n'est pas chiffrée. Une base écrite en clair par une version
  /// précédente est chiffrée sur place à la première ouverture avec une clé.
  static Future<Stockage> ouvrir(
    DatabaseFactory fabrique,
    String chemin, {
    String? cle,
  }) async {
    if (cle != null && estEnClair(chemin)) {
      final ancienne = await fabrique.openDatabase(chemin);
      await ancienne.rawQuery("PRAGMA rekey = '${_echapper(cle)}'");
      await ancienne.close();
    }
    final db = await fabrique.openDatabase(
      chemin,
      options: OpenDatabaseOptions(
        // La clé doit être donnée avant toute lecture du fichier.
        onConfigure: cle == null
            ? null
            : (db) async {
                await db.rawQuery("PRAGMA key = '${_echapper(cle)}'");
                // Mauvaise clé, ou moteur sans chiffrement : échouer tout de suite.
                await db.rawQuery('SELECT count(*) FROM sqlite_master');
                final mc = await db.rawQuery("PRAGMA cipher");
                if (mc.isEmpty) {
                  throw StateError('moteur SQLite sans chiffrement');
                }
              },
        version: 5,
        onUpgrade: (db, ancienne, _) async {
          if (ancienne < 2) await _creerTableModification(db);
          if (ancienne < 3) await _creerTableSignalement(db);
          if (ancienne < 4) {
            if (ancienne >= 2) {
              for (final col in [
                'npi TEXT',
                "quartier TEXT NOT NULL DEFAULT ''",
                "profession TEXT NOT NULL DEFAULT ''",
              ]) {
                await db.execute('ALTER TABLE modification ADD COLUMN $col');
              }
            }
            await _creerTableEngagement(db);
          }
          if (ancienne < 5) await _creerTableNotification(db);
        },
        onCreate: (db, _) async {
          // `saisie` : numéro croissant qui garde l'ordre de saisie,
          // indépendamment de l'heure du téléphone.
          await db.execute('''
            CREATE TABLE cotisation (
              saisie      INTEGER PRIMARY KEY AUTOINCREMENT,
              id          TEXT NOT NULL UNIQUE,
              tontine     TEXT NOT NULL,
              tour        INTEGER NOT NULL,
              membre      TEXT NOT NULL,
              montant     INTEGER NOT NULL,
              collecteur  TEXT NOT NULL,
              cree_le     TEXT NOT NULL,
              etat        TEXT NOT NULL,
              motif       TEXT,
              doublon     INTEGER NOT NULL DEFAULT 0,
              solde_tour  INTEGER
            )''');
          await db.execute(
            'CREATE TABLE parametre (cle TEXT PRIMARY KEY, valeur TEXT NOT NULL)',
          );
          await _creerTableModification(db);
          await _creerTableSignalement(db);
          await _creerTableEngagement(db);
          await _creerTableNotification(db);
        },
      ),
    );
    final s = Stockage._(db);
    await s._migrerTontineUnique();
    return s;
  }

  static Future<void> _creerTableModification(Database db) => db.execute('''
        CREATE TABLE modification (
          saisie      INTEGER PRIMARY KEY AUTOINCREMENT,
          tontine     TEXT NOT NULL,
          membre      TEXT NOT NULL,
          nom         TEXT NOT NULL,
          prenom      TEXT NOT NULL,
          age         INTEGER NOT NULL,
          telephone   TEXT,
          npi         TEXT,
          quartier    TEXT NOT NULL DEFAULT '',
          profession  TEXT NOT NULL DEFAULT '',
          contexte    TEXT NOT NULL,
          auteur      TEXT NOT NULL,
          inscription INTEGER NOT NULL,
          cree_le     TEXT NOT NULL,
          etat        TEXT NOT NULL,
          motif       TEXT,
          en_conflit  INTEGER NOT NULL DEFAULT 0
        )''');

  static Future<void> _creerTableSignalement(Database db) => db.execute('''
        CREATE TABLE signalement (
          saisie      INTEGER PRIMARY KEY AUTOINCREMENT,
          id          TEXT NOT NULL UNIQUE,
          tontine     TEXT NOT NULL,
          collecteur  TEXT NOT NULL,
          message     TEXT NOT NULL,
          membre      TEXT NOT NULL,
          cree_le     TEXT NOT NULL,
          etat        TEXT NOT NULL,
          motif       TEXT
        )''');

  static Future<void> _creerTableEngagement(Database db) => db.execute('''
        CREATE TABLE engagement (
          saisie              INTEGER PRIMARY KEY AUTOINCREMENT,
          id                  TEXT NOT NULL UNIQUE,
          tontine             TEXT NOT NULL,
          membre              TEXT NOT NULL,
          reglement_version   TEXT NOT NULL,
          reglement_empreinte TEXT NOT NULL,
          signature_png       TEXT NOT NULL,
          collecteur          TEXT NOT NULL,
          signe_le            TEXT NOT NULL,
          etat                TEXT NOT NULL,
          motif               TEXT
        )''');

  /// Le fichier est-il une base SQLite en clair ? Une base chiffrée ne commence
  /// pas par l'en-tête « SQLite format 3 ».
  static bool estEnClair(String chemin) {
    final f = File(chemin);
    if (!f.existsSync() || f.lengthSync() < 16) return false;
    final debut = f.openSync()..setPositionSync(0);
    try {
      return utf8.decode(debut.readSync(15), allowMalformed: true) ==
          'SQLite format 3';
    } finally {
      debut.closeSync();
    }
  }

  static String _echapper(String cle) => cle.replaceAll("'", "''");

  /// Portail membre : notifications reçues par MQTT (RG6). L'identifiant
  /// d'événement est la clé : un message reçu deux fois (QoS 1 = au moins une
  /// fois) n'est gardé qu'une fois.
  static Future<void> _creerTableNotification(Database db) => db.execute('''
        CREATE TABLE notification (
          id_evenement TEXT PRIMARY KEY,
          sujet        TEXT NOT NULL,
          corps        TEXT NOT NULL,
          recu_le      TEXT NOT NULL,
          lue          INTEGER NOT NULL DEFAULT 0
        )''');

  /// Garde une notification ; renvoie faux si elle était déjà là (doublon).
  Future<bool> ajouterNotification(
    String idEvenement,
    String sujet,
    Map<String, Object?> corps,
  ) async {
    final n = await _db.insert('notification', {
      'id_evenement': idEvenement,
      'sujet': sujet,
      'corps': jsonEncode(corps),
      'recu_le': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return n != 0;
  }

  /// Notifications, la plus récente d'abord.
  Future<List<Map<String, Object?>>> notifications() async {
    final lignes = await _db.query('notification', orderBy: 'recu_le DESC');
    return [
      for (final l in lignes)
        {
          ...(jsonDecode(l['corps'] as String) as Map<String, Object?>),
          'id_evenement': l['id_evenement'],
          'recu_le': l['recu_le'],
          'lue': l['lue'] == 1,
        },
    ];
  }

  Future<void> marquerNotificationsLues() =>
      _db.update('notification', {'lue': 1}, where: 'lue = 0');

  Future<void> effacerNotifications() => _db.delete('notification');

  /// Version 1 : une seule tontine, sous la clé « tontine ».
  Future<void> _migrerTontineUnique() async {
    final ancienne = await lire('tontine');
    if (ancienne == null) return;
    await garderTontine(jsonDecode(ancienne) as Map<String, Object?>);
    await _db.delete('parametre', where: 'cle = ?', whereArgs: ['tontine']);
  }

  Future<void> fermer() => _db.close();

  // ------------------------------------------------------------ cotisations
  Future<void> ajouter(Cotisation c) => _db.insert('cotisation', c.versLigne());

  /// Cotisations à envoyer, dans l'ordre de saisie.
  Future<List<Cotisation>> enAttente() async {
    final lignes = await _db.query(
      'cotisation',
      where: 'etat = ?',
      whereArgs: [EtatCotisation.enAttente.code],
      orderBy: 'saisie',
    );
    return lignes.map(Cotisation.depuisLigne).toList();
  }

  /// Cotisations et modifications de fiches qui attendent d'être envoyées.
  Future<int> nombreEnAttente() async {
    final r = await _db.rawQuery(
      'SELECT (SELECT COUNT(*) FROM cotisation WHERE etat = ?1) + '
      '(SELECT COUNT(*) FROM modification WHERE etat = ?1) + '
      '(SELECT COUNT(*) FROM signalement WHERE etat = ?1) + '
      '(SELECT COUNT(*) FROM engagement WHERE etat = ?1) AS n',
      [EtatCotisation.enAttente.code],
    );
    return r.first['n'] as int;
  }

  /// Toutes les cotisations, la plus récente en premier (affichage).
  Future<List<Cotisation>> toutes() async {
    final lignes = await _db.query('cotisation', orderBy: 'saisie DESC');
    return lignes.map(Cotisation.depuisLigne).toList();
  }

  Future<void> marquerSynchronisee(
    String id, {
    required bool doublon,
    int? soldeTour,
  }) => _db.update(
    'cotisation',
    {
      'etat': EtatCotisation.synchronisee.code,
      'doublon': doublon ? 1 : 0,
      'solde_tour': soldeTour,
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> marquerRejetee(String id, String motif) => _db.update(
    'cotisation',
    {'etat': EtatCotisation.rejetee.code, 'motif': motif},
    where: 'id = ?',
    whereArgs: [id],
  );

  // ------------------------------------------------------------ paramètres
  Future<String?> lire(String cle) async {
    final r = await _db.query('parametre', where: 'cle = ?', whereArgs: [cle]);
    return r.isEmpty ? null : r.first['valeur'] as String;
  }

  Future<void> ecrire(String cle, String valeur) => _db.insert('parametre', {
    'cle': cle,
    'valeur': valeur,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  // ------------------------------------------------------------ fiches des membres
  Future<void> ajouterModification(ModificationFiche m) =>
      _db.insert('modification', m.versLigne());

  Future<List<ModificationFiche>> modificationsEnAttente() async {
    final lignes = await _db.query(
      'modification',
      where: 'etat = ?',
      whereArgs: [EtatCotisation.enAttente.code],
      orderBy: 'saisie',
    );
    return lignes.map(ModificationFiche.depuisLigne).toList();
  }

  Future<List<ModificationFiche>> modifications() async {
    final lignes = await _db.query('modification', orderBy: 'saisie DESC');
    return lignes.map(ModificationFiche.depuisLigne).toList();
  }

  Future<void> marquerModificationEnvoyee(
    int saisie, {
    required bool enConflit,
    String? motif,
  }) => _db.update(
    'modification',
    {
      'etat': EtatCotisation.synchronisee.code,
      'en_conflit': enConflit ? 1 : 0,
      'motif': motif,
    },
    where: 'saisie = ?',
    whereArgs: [saisie],
  );

  Future<void> marquerModificationRejetee(int saisie, String motif) =>
      _db.update(
        'modification',
        {'etat': EtatCotisation.rejetee.code, 'motif': motif},
        where: 'saisie = ?',
        whereArgs: [saisie],
      );

  // ------------------------------------------------------------ engagements (règlement signé)
  Future<void> ajouterEngagement(Engagement e) =>
      _db.insert('engagement', e.versLigne());

  Future<List<Engagement>> engagementsEnAttente() async {
    final lignes = await _db.query(
      'engagement',
      where: 'etat = ?',
      whereArgs: [EtatCotisation.enAttente.code],
      orderBy: 'saisie',
    );
    return lignes.map(Engagement.depuisLigne).toList();
  }

  /// Membres qui ont signé sur ce téléphone (envoyé ou non).
  Future<Set<String>> membresAyantSigne(String tontine) async {
    final lignes = await _db.query(
      'engagement',
      columns: ['membre'],
      where: 'tontine = ? AND etat != ?',
      whereArgs: [tontine, EtatCotisation.rejetee.code],
    );
    return lignes.map((l) => l['membre'] as String).toSet();
  }

  Future<void> marquerEngagement(
    String id,
    EtatCotisation etat, {
    String? motif,
  }) => _db.update(
    'engagement',
    {'etat': etat.code, 'motif': motif},
    where: 'id = ?',
    whereArgs: [id],
  );

  // ------------------------------------------------------------ signalements
  Future<void> ajouterSignalement(Signalement s) =>
      _db.insert('signalement', s.versLigne());

  Future<List<Signalement>> signalementsEnAttente() async {
    final lignes = await _db.query(
      'signalement',
      where: 'etat = ?',
      whereArgs: [EtatCotisation.enAttente.code],
      orderBy: 'saisie',
    );
    return lignes.map(Signalement.depuisLigne).toList();
  }

  Future<List<Signalement>> signalements() async {
    final lignes = await _db.query('signalement', orderBy: 'saisie DESC');
    return lignes.map(Signalement.depuisLigne).toList();
  }

  Future<void> marquerSignalement(
    String id,
    EtatCotisation etat, {
    String? motif,
  }) => _db.update(
    'signalement',
    {'etat': etat.code, 'motif': motif},
    where: 'id = ?',
    whereArgs: [id],
  );

  // ------------------------------------------------------------ tontines du collecteur
  /// Identifiants des tontines dont le collecteur a la charge, dans l'ordre d'ajout.
  Future<List<String>> mesTontines() async {
    final texte = await lire('mes_tontines');
    return texte == null ? [] : (jsonDecode(texte) as List).cast<String>();
  }

  Future<void> retirerTontine(String id) async {
    final ids = await mesTontines()
      ..remove(id);
    await ecrire('mes_tontines', jsonEncode(ids));
  }

  /// Fiche d'une tontine gardée en cache : membres, montant, tour courant.
  Future<Map<String, Object?>?> tontine(String id) async {
    final texte = await lire('tontine:$id');
    return texte == null ? null : jsonDecode(texte) as Map<String, Object?>;
  }

  /// Met la tontine en cache et l'ajoute à « mes tontines ».
  Future<void> garderTontine(Map<String, Object?> t) async {
    final id = t['id'] as String;
    await ecrire('tontine:$id', jsonEncode(t));
    final ids = await mesTontines();
    if (!ids.contains(id)) {
      await ecrire('mes_tontines', jsonEncode([...ids, id]));
    }
  }
}
