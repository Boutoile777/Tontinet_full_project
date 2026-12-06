/// TontiNet — application du collecteur (jalon J3).
///
/// Le collecteur enregistre les cotisations payées en espèces, même sans
/// réseau (RG2). Chaque saisie est écrite d'abord dans la base locale avec un
/// identifiant unique (RG3), puis envoyée au serveur dès que possible.
///
/// Rôles : le collecteur inscrit les membres, encaisse, corrige les fiches et
/// signale les problèmes. L'organisatrice crée les tontines, lui en confie la
/// charge et tranche les conflits : ce n'est pas dans cette application.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:http/http.dart' as http;

import 'coffre.dart';
import 'membre.dart';
import 'collecte.dart';
import 'ecrans/accueil.dart';
import 'ecrans/communs.dart';
import 'ecrans/connexion.dart';
import 'ecrans/journal.dart';
import 'ecrans/membres.dart';
import 'ecrans/parametres.dart';
import 'ecrans/espace_membre.dart';
import 'ecrans/portail_membre.dart';
import 'ecrans/tontines.dart';
import 'stockage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Même moteur partout (sqlite3 + SQLite3 Multiple Ciphers, voir pubspec.yaml) :
  // la base locale est chiffrée sur Android comme sur Linux (RG7).
  sqfliteFfiInit();
  final String dossier;
  if (Platform.isAndroid || Platform.isIOS) {
    dossier = await sqflite.getDatabasesPath();
  } else {
    dossier = p.join(Platform.environment['HOME'] ?? '.', '.tontinet');
  }
  final stockage = await Stockage.ouvrir(
    databaseFactoryFfi,
    p.join(dossier, 'tontinet.db'),
    cle: await cleDeLaBase(const CoffreSecurise()),
  );
  final ac = (await rootBundle.load('assets/ca.crt')).buffer.asUint8List();
  runApp(ApplicationTontiNet(stockage: stockage, certificatAc: ac));
}

class ApplicationTontiNet extends StatefulWidget {
  const ApplicationTontiNet({
    super.key,
    required this.stockage,
    required this.certificatAc,
    this.coffre,
    this.client,
    this.recepteur,
  });

  final Stockage stockage;
  final List<int> certificatAc;

  /// Pour les tests : coffre en mémoire, faux serveur.
  final Coffre? coffre;
  final http.Client? client;

  /// Pour les tests : réception des notifications sans courtier MQTT.
  final Recepteur? recepteur;

  @override
  State<ApplicationTontiNet> createState() => _ApplicationTontiNetState();
}

class _ApplicationTontiNetState extends State<ApplicationTontiNet>
    with WidgetsBindingObserver {
  late final Collecte c = Collecte(
    widget.stockage,
    widget.certificatAc,
    coffre: widget.coffre,
    client: widget.client,
  )..changerEspace = () => _choisir('membre');

  /// Portail membre (lecture et notifications).
  late final EspaceMembre m = EspaceMembre(
    widget.stockage,
    widget.certificatAc,
    coffre: widget.coffre,
    client: widget.client,
    recepteur: widget.recepteur,
  );

  /// Espace choisi sur ce téléphone : « membre », « collecteur », ou pas encore.
  String? portail;
  bool portailLu = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.demarrer();
    _lirePortail();
  }

  Future<void> _lirePortail() async {
    var p = await widget.stockage.lire('portail');
    // Avant les deux portails, l'application était celle du collecteur.
    if (p == null && await widget.stockage.lire('collecteur') != null) {
      p = 'collecteur';
    }
    if (p == 'membre') await m.demarrer();
    setState(() {
      portail = p;
      portailLu = true;
    });
  }

  Future<void> _choisir(String? p) async {
    await widget.stockage.ecrire('portail', p ?? '');
    if (p == 'membre' && !m.pret) await m.demarrer();
    setState(() => portail = (p == null || p.isEmpty) ? null : p);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.dispose();
    m.dispose();
    super.dispose();
  }

  /// Observateur du cycle de vie (TP5 q6) ; au retour au premier plan, on
  /// synchronise (TP6 q4).
  @override
  void didChangeAppLifecycleState(AppLifecycleState etat) {
    debugPrint('[cycle de vie] $etat');
    if (etat == AppLifecycleState.resumed &&
        portail == 'membre' &&
        m.connecte) {
      m.actualiser();
    } else if (etat == AppLifecycleState.resumed && c.pret) {
      c.synchroniser();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([c, m]),
    builder: (context, _) => MaterialApp(
      title: 'TontiNet',
      debugShowCheckedModeBanner: false,
      theme: themeTontiNet(gras: c.texteGras),
      darkTheme: themeTontiNet(luminosite: Brightness.dark, gras: c.texteGras),
      themeMode: switch (c.modeTheme) {
        ModeTheme.systeme => ThemeMode.system,
        ModeTheme.clair => ThemeMode.light,
        ModeTheme.sombre => ThemeMode.dark,
      },
      // Taille du texte choisie par le collecteur, en plus de celle du téléphone.
      builder: (context, enfant) {
        final mq = MediaQuery.of(context);
        final base = mq.textScaler.scale(1);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(base * c.tailleTexte),
          ),
          child: enfant!,
        );
      },
      home: !c.pret || !portailLu
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : portail == null
          ? EcranChoixEspace(surChoix: _choisir)
          : portail == 'membre'
          ? (!m.pret
                ? const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  )
                : m.connecte
                ? AccueilMembre(m, reglages: c)
                : EcranConnexionMembre(
                    m,
                    changerEspace: () => _choisir('collecteur'),
                  ))
          : !c.connecte
          ? EcranConnexion(c)
          : c.doitChanger
          ? EcranNouveauMotDePasse(c)
          : Coquille(c),
    ),
  );
}

/// Structure commune : barre de titre, bandeau réseau, quatre onglets
/// (Collecte, Membres, Journal, Tontines).
class Coquille extends StatefulWidget {
  const Coquille(this.c, {super.key});

  final Collecte c;

  @override
  State<Coquille> createState() => _CoquilleState();
}

class _CoquilleState extends State<Coquille> {
  Collecte get c => widget.c;
  int onglet = 0;

  @override
  Widget build(BuildContext context) {
    final primaire = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Expanded(
              child: InkWell(
                key: const Key('changer-tontine'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() => onglet = 3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Marque(taille: 20),
                    if (c.tontine != null)
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              c.nomTontine,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: primaire,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.expand_more_rounded,
                            size: 18,
                            color: primaire,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              key: const Key('parametres'),
              customBorder: const CircleBorder(),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => EcranParametres(c)),
              ),
              child: Tooltip(
                message: 'Mon compte',
                child: Avatar(c.nomCollecteur, rayon: 18),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (c.tontine != null || c.enAttente > 0)
            BandeauReseau(c, onEnvoyer: () => c.synchroniser()),
          Expanded(
            child: IndexedStack(
              index: onglet,
              children: [
                EcranAccueil(c),
                EcranMembres(c),
                EcranJournal(c),
                EcranTontines(c, surChoix: () => setState(() => onglet = 0)),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: onglet,
        onDestinationSelected: (i) => setState(() => onglet = i),
        destinations: [
          NavigationDestination(
            icon: Icon(
              c.inscriptionsOuvertes
                  ? Icons.how_to_reg_outlined
                  : Icons.payments_outlined,
            ),
            selectedIcon: Icon(
              c.inscriptionsOuvertes
                  ? Icons.how_to_reg_rounded
                  : Icons.payments_rounded,
            ),
            label: c.inscriptionsOuvertes ? 'Inscriptions' : 'Collecte',
          ),
          const NavigationDestination(
            icon: Icon(Icons.people_outline_rounded),
            selectedIcon: Icon(Icons.people_rounded),
            label: 'Membres',
          ),
          NavigationDestination(
            icon: Badge(
              key: const Key('badge-attente'),
              isLabelVisible: c.enAttente > 0,
              label: Text('${c.enAttente}'),
              child: const Icon(Icons.receipt_long_outlined),
            ),
            selectedIcon: const Icon(Icons.receipt_long_rounded),
            label: 'Journal',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: c.mesTontines.length > 1,
              label: Text('${c.mesTontines.length}'),
              backgroundColor: context.succes,
              child: const Icon(Icons.folder_copy_outlined),
            ),
            selectedIcon: const Icon(Icons.folder_copy_rounded),
            label: 'Tontines',
          ),
        ],
      ),
    );
  }
}
