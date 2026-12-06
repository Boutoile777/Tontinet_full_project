/// Synchronisation de la file d'envoi (TP6, questions 3 et 4).
///
/// - une seule synchronisation à la fois ;
/// - envoi dans l'ordre de saisie ;
/// - arrêt au premier échec réseau, puis nouvel essai avec recul exponentiel
///   (2, 4, 8… 64 s) ;
/// - un refus définitif du serveur (404, 409, 422) ne bloque pas la file : la cotisation
///   est marquée « rejetée » et on passe à la suivante.
///
/// Panne entre l'accusé du serveur et la mise à jour locale (application tuée) :
/// la cotisation est encore « en attente » au redémarrage, elle est renvoyée avec
/// le même identifiant et le serveur répond `doublon: true`. Rien n'est perdu,
/// rien n'est compté deux fois.
library;

import 'dart:async';
import 'dart:math';

import 'api.dart';
import 'modeles.dart';
import 'stockage.dart';

class BilanSynchro {
  int envoyees = 0;
  int doublons = 0;
  int rejetees = 0;
  int fiches = 0;
  int conflits = 0;
  int signalements = 0;
  int engagements = 0;

  /// Raison de l'arrêt si le serveur était injoignable, sinon null.
  String? interruption;

  @override
  String toString() => interruption == null
      ? '$envoyees envoyée(s), dont $doublons doublon(s) ; $rejetees rejetée(s)'
            '${fiches > 0 ? ' ; $fiches fiche(s) mise(s) à jour' : ''}'
            '${conflits > 0 ? ' dont $conflits en conflit' : ''}'
            '${engagements > 0 ? ' ; $engagements règlement(s) signé(s)' : ''}'
            '${signalements > 0 ? ' ; $signalements signalement(s) transmis' : ''}'
      : '$envoyees envoyée(s) puis arrêt : $interruption';
}

class Synchroniseur {
  Synchroniseur(
    this.stockage,
    this.api, {
    this.reculMin = const Duration(seconds: 2),
    this.reculMax = const Duration(seconds: 64),
    this.surChangement,
  });

  final Stockage stockage;
  final Api api;
  final Duration reculMin;
  final Duration reculMax;

  /// Appelé après chaque changement d'état (rafraîchir l'écran).
  final void Function()? surChangement;

  Future<BilanSynchro>? _enCours;
  Timer? _minuteur;
  Duration? _recul;
  DateTime? prochainEssai;
  BilanSynchro? dernierBilan;

  /// Délai du prochain essai automatique (null si rien n'est planifié).
  Duration? get recul => _recul;

  bool get enCours => _enCours != null;

  /// Lance une synchronisation ; si une est déjà en cours, renvoie la même.
  Future<BilanSynchro> synchroniser() =>
      _enCours ??= _executer().whenComplete(() => _enCours = null);

  Future<BilanSynchro> _executer() async {
    _minuteur?.cancel();
    prochainEssai = null;
    final bilan = BilanSynchro();
    surChangement?.call();

    // On relit la file à chaque passe : une saisie faite pendant l'envoi part aussi.
    while (true) {
      final file = await stockage.enAttente();
      if (file.isEmpty) break;
      for (final c in file) {
        final r = await api.envoyer(c);
        switch (r) {
          case Acceptee(:final doublon, :final soldeTour):
            await stockage.marquerSynchronisee(
              c.id,
              doublon: doublon,
              soldeTour: soldeTour,
            );
            bilan.envoyees++;
            if (doublon) bilan.doublons++;
          case Refusee(:final code, :final motif):
            await stockage.marquerRejetee(c.id, '$code : $motif');
            bilan.rejetees++;
          case Injoignable(:final raison):
            bilan.interruption = raison;
            _planifierNouvelEssai();
            return _terminer(bilan);
        }
        surChangement?.call();
      }
    }

    // Puis les fiches des membres modifiées sur le téléphone, mêmes règles.
    while (true) {
      final file = await stockage.modificationsEnAttente();
      if (file.isEmpty) break;
      for (final m in file) {
        final r = await api.ecrireFiche(m);
        switch (r) {
          case Acceptee(:final corps):
            final conflit = corps['en_conflit'] == true;
            await stockage.marquerModificationEnvoyee(
              m.saisie!,
              enConflit: conflit,
              motif: corps['statut'] == 'obsolete'
                  ? 'une version plus récente existait déjà'
                  : (conflit
                        ? 'modifiée en même temps ailleurs : l\'organisatrice tranchera'
                        : null),
            );
            bilan.fiches++;
            if (conflit) bilan.conflits++;
          case Refusee(:final code, :final motif):
            await stockage.marquerModificationRejetee(
              m.saisie!,
              '$code : $motif',
            );
            bilan.rejetees++;
          case Injoignable(:final raison):
            bilan.interruption = raison;
            _planifierNouvelEssai();
            return _terminer(bilan);
        }
        surChangement?.call();
      }
    }
    // Les règlements signés, après les fiches (le membre existe alors au serveur).
    for (final e in await stockage.engagementsEnAttente()) {
      final r = await api.engager(e);
      switch (r) {
        case Acceptee():
          await stockage.marquerEngagement(e.id, EtatCotisation.synchronisee);
          bilan.engagements++;
        case Refusee(:final code, :final motif):
          await stockage.marquerEngagement(
            e.id,
            EtatCotisation.rejetee,
            motif: '$code : $motif',
          );
          bilan.rejetees++;
        case Injoignable(:final raison):
          bilan.interruption = raison;
          _planifierNouvelEssai();
          return _terminer(bilan);
      }
      surChangement?.call();
    }

    // Enfin les signalements à l'organisatrice.
    for (final sig in await stockage.signalementsEnAttente()) {
      final r = await api.signaler(sig);
      switch (r) {
        case Acceptee():
          await stockage.marquerSignalement(
            sig.id,
            EtatCotisation.synchronisee,
          );
          bilan.signalements++;
        case Refusee(:final code, :final motif):
          await stockage.marquerSignalement(
            sig.id,
            EtatCotisation.rejetee,
            motif: '$code : $motif',
          );
          bilan.rejetees++;
        case Injoignable(:final raison):
          bilan.interruption = raison;
          _planifierNouvelEssai();
          return _terminer(bilan);
      }
      surChangement?.call();
    }
    _recul = null; // succès : le recul repart de 2 s au prochain échec
    return _terminer(bilan);
  }

  BilanSynchro _terminer(BilanSynchro bilan) {
    dernierBilan = bilan;
    surChangement?.call();
    return bilan;
  }

  void _planifierNouvelEssai() {
    final precedent = _recul;
    _recul = precedent == null
        ? reculMin
        : Duration(
            milliseconds: min(
              precedent.inMilliseconds * 2,
              reculMax.inMilliseconds,
            ),
          );
    prochainEssai = DateTime.now().add(_recul!);
    _minuteur = Timer(_recul!, synchroniser);
  }

  void arreter() => _minuteur?.cancel();
}
