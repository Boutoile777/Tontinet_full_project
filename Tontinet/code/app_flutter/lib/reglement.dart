/// Règlement intérieur de la tontine, lu au membre avant qu'il signe.
///
/// Le texte est complété avec les paramètres de la tontine (nom, montant,
/// nombre de membres). Son empreinte SHA-256 est envoyée avec la signature :
/// elle prouve quel texte exact le membre a accepté.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'theme.dart';

const versionReglement = '1';

class Article {
  const Article(this.titre, this.points);
  final String titre;
  final List<String> points;
}

class Reglement {
  Reglement(this.articles, this.nomTontine);

  final List<Article> articles;
  final String nomTontine;
  String get version => versionReglement;

  /// Texte complet, tel qu'il est haché.
  String get texte => [
    'Règlement intérieur — $nomTontine (version $version)',
    for (final a in articles) ...[a.titre, for (final p in a.points) '- $p'],
  ].join('\n');

  String get empreinte => sha256.convert(utf8.encode(texte)).toString();
}

Reglement reglementDe(Map<String, Object?> tontine) {
  final nom = tontine['nom'] as String? ?? 'la tontine';
  final montant = francs(tontine['montant'] as int? ?? 0);
  final n = tontine['nb_membres'] as int? ?? 0;
  final frequence = switch (tontine['frequence']) {
    'QUOTIDIENNE' => 'chaque jour',
    'QUINZAINE' => 'toutes les deux semaines',
    'MENSUELLE' => 'chaque mois',
    'BIMESTRIELLE' => 'tous les deux mois',
    'TRIMESTRIELLE' => 'tous les trois mois',
    'SEMESTRIELLE' => 'tous les six mois',
    'ANNUELLE' => 'chaque année',
    _ => 'chaque semaine',
  };
  return Reglement([
    Article('1. Objet', [
      'La tontine « $nom » réunit $n membres. Chacun verse $montant $frequence.',
      'À chaque tour, un seul membre reçoit la cagnotte. L\'ordre des bénéficiaires est fixé par l\'organisatrice avant le lancement.',
    ]),
    Article('2. Ce que je m\'engage à faire', [
      'Verser $montant à chaque tour, jusqu\'au dernier, y compris après avoir reçu la cagnotte.',
      'Payer en espèces au collecteur désigné, et lui demander le code du reçu.',
      'Prévenir le collecteur si je change de numéro de téléphone ou de quartier.',
      'Respecter l\'ordre des bénéficiaires.',
    ]),
    Article('3. Ce qui est interdit', [
      'Quitter la tontine avant la fin sans l\'accord de l\'organisatrice.',
      'Remettre ma cotisation à une autre personne que le collecteur désigné.',
      'Donner une fausse identité, un faux NPI ou le numéro de quelqu\'un d\'autre.',
      'Demander à changer de tour une fois la tontine lancée, sauf accord de l\'organisatrice.',
    ]),
    Article('4. Retards', [
      'La cagnotte d\'un tour n\'est versée que lorsque toutes les cotisations sont reçues : un retard pénalise tous les membres.',
      'Les mesures en cas de retard répété sont décidées par l\'organisatrice.',
    ]),
    Article('5. Versement', [
      'Dès que le tour est complet, la cagnotte est versée automatiquement, une seule fois, au bénéficiaire.',
      'Chaque membre est prévenu de l\'enregistrement de sa cotisation et du nom du bénéficiaire.',
    ]),
    Article('6. Données personnelles', [
      'Mon nom, mon téléphone, mon NPI, mon quartier et ma profession servent uniquement à la tontine.',
      'Ils circulent chiffrés ; mon numéro et mon NPI ne sont jamais affichés en entier.',
    ]),
    Article('7. Désaccords', [
      'En cas de désaccord ou d\'erreur, le collecteur prévient l\'organisatrice, qui tranche.',
    ]),
  ], nom);
}
