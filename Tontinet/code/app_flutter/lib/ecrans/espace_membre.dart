/// Espace du membre, en lecture seule : quatre onglets.
///
///   Accueil        le tour en cours, ma cotisation, mon tour, les dernières nouvelles
///   Mes tours      la frise de tous les tours et mes reçus
///   Notifications  tout ce que le service m'a envoyé (RG6), par jour et par genre
///   Profil         ma fiche (numéros masqués, RG7), mes notifications, mon mot de passe
library;

import 'package:material_ui/material_ui.dart';

import '../membre.dart';
import '../theme.dart';
import 'communs.dart';
import '../collecte.dart';
import 'connexion.dart' show ChampMotDePasse, MessageErreur;
import 'parametres.dart' show CarteAffichage;

// ------------------------------------------------------------ couleurs par genre
extension _Genres on BuildContext {
  Color couleurGenre(GenreNotification g) => switch (g) {
    GenreNotification.cotisation => succes,
    GenreNotification.monTour => attente,
    GenreNotification.fiche => primaire,
    GenreNotification.versement => attenue,
  };
}

IconData iconeGenre(GenreNotification g) => switch (g) {
  GenreNotification.cotisation => Icons.receipt_long_rounded,
  GenreNotification.monTour => Icons.emoji_events_rounded,
  GenreNotification.fiche => Icons.edit_note_rounded,
  GenreNotification.versement => Icons.payments_rounded,
};

// ------------------------------------------------------------ coquille
class AccueilMembre extends StatefulWidget {
  const AccueilMembre(this.m, {super.key, required this.reglages});
  final EspaceMembre m;

  /// Réglages d'affichage du téléphone (partagés avec l'espace collecteur).
  final Collecte reglages;

  @override
  State<AccueilMembre> createState() => _AccueilMembreState();
}

class _AccueilMembreState extends State<AccueilMembre> {
  int onglet = 0;
  Map<String, Object?>? _montree;

  EspaceMembre get m => widget.m;

  void _aller(int i) {
    setState(() => onglet = i);
    if (i == 2) m.marquerLues();
  }

  @override
  Widget build(BuildContext context) {
    _bandeauNotification(context);
    final pages = [
      _Accueil(m, voirNotifications: () => _aller(2)),
      _MesTours(m),
      _Notifications(m),
      _Profil(m, widget.reglages),
    ];
    return Scaffold(
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: KeyedSubtree(key: ValueKey(onglet), child: pages[onglet]),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: onglet,
        onDestinationSelected: _aller,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Accueil',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month_rounded),
            label: 'Mes tours',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: m.nonLues > 0,
              label: Text('${m.nonLues}'),
              child: const Icon(Icons.notifications_outlined),
            ),
            selectedIcon: const Icon(Icons.notifications_rounded),
            label: 'Notifications',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profil',
          ),
        ],
      ),
    );
  }

  /// Une notification qui arrive pendant l'utilisation : bandeau flottant.
  void _bandeauNotification(BuildContext context) {
    final d = m.derniere;
    if (d == null || identical(d, _montree)) return;
    _montree = d;
    final n = m.decrire(d);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('notification-recue'),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              Icon(iconeGenre(n.genre), color: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      n.titre,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(n.texte),
                  ],
                ),
              ),
            ],
          ),
          action: SnackBarAction(label: 'Voir', onPressed: () => _aller(2)),
        ),
      );
    });
  }
}

// ------------------------------------------------------------ éléments communs
class _EnTete extends StatelessWidget {
  const _EnTete(this.titre, {this.surtitre, this.sousTitre, this.action});
  final String titre;

  /// Petite ligne au-dessus du titre (« Bonjour, Awa »).
  final String? surtitre;
  final String? sousTitre;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (surtitre != null)
                Text(
                  surtitre!,
                  style: TextStyle(
                    color: context.attenue,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                titre,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              if (sousTitre != null)
                Text(sousTitre!, style: TextStyle(color: context.attenue)),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.titre, {this.action});
  final String titre;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 0, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            titre.toUpperCase(),
            style: TextStyle(
              color: context.attenue,
              fontSize: 12,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class _EtatNotifications extends StatelessWidget {
  const _EtatNotifications(this.m);
  final EspaceMembre m;

  @override
  Widget build(BuildContext context) {
    final ok = m.notificationsActives;
    return Tooltip(
      message: ok
          ? 'Notifications actives'
          : 'Notifications en pause : pas de connexion',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: (ok ? context.succes : context.attenue).withValues(
            alpha: 0.12,
          ),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ok
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_off_rounded,
              key: const Key('etat-notifications'),
              size: 16,
              color: ok ? context.succes : context.attenue,
            ),
            const SizedBox(width: 6),
            Text(
              ok ? 'En direct' : 'Hors ligne',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ok ? context.succes : context.attenue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Choix de la tontine quand le membre en a plusieurs.
class _ChoixTontine extends StatelessWidget {
  const _ChoixTontine(this.m);
  final EspaceMembre m;

  @override
  Widget build(BuildContext context) {
    if (m.tontines.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final t in m.tontines)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${t['nom']}'),
                selected: t['id'] == m.tontine?['id'],
                onSelected: (_) => m.choisirTontine('${t['id']}'),
              ),
            ),
        ],
      ),
    );
  }
}

class _Vide extends StatelessWidget {
  const _Vide(this.icone, this.titre, this.texte);
  final IconData icone;
  final String titre;
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
    child: Column(
      children: [
        Pastille(icone, context.primaire, taille: 72),
        const SizedBox(height: 16),
        Text(
          titre,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          texte,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.attenue),
        ),
      ],
    ),
  );
}

List<Map<String, Object?>> _tours(Map<String, Object?> t) =>
    (t['tours'] as List).cast<Map<String, Object?>>();

// ------------------------------------------------------------ 1. accueil
class _Accueil extends StatelessWidget {
  const _Accueil(this.m, {required this.voirNotifications});
  final EspaceMembre m;
  final VoidCallback voirNotifications;

  @override
  Widget build(BuildContext context) {
    final t = m.tontine;
    final prenom = (t?['mes_infos'] as Map?)?['prenom'] as String?;
    return RefreshIndicator(
      onRefresh: m.actualiser,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _EnTete(
            t == null ? 'Votre espace membre' : '${t['nom']}',
            surtitre:
                'Bonjour${prenom == null || prenom.isEmpty ? '' : ', $prenom'}',
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _EtatNotifications(m),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: voirNotifications,
                  style: IconButton.styleFrom(
                    backgroundColor: context.carte,
                    side: BorderSide(color: context.bordure),
                  ),
                  // simple point : le nombre est sur l'onglet Notifications
                  icon: Badge(
                    isLabelVisible: m.nonLues > 0,
                    child: const Icon(Icons.notifications_none_rounded),
                  ),
                ),
              ],
            ),
          ),
          _ChoixTontine(m),
          if (m.erreur != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(m.erreur!, style: TextStyle(color: context.alerte)),
            ),
          if (t == null && m.moi != null)
            const _Vide(
              Icons.savings_outlined,
              'Aucune tontine pour ce numéro',
              'Dès que votre collecteur vous inscrit, elle apparaît ici.',
            ),
          if (t != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 8),
                  _CarteHeros(t),
                  if (t['phase'] != 'CREEE') ...[
                    const SizedBox(height: 12),
                    _MaCotisation(t),
                    const SizedBox(height: 12),
                    _MonTour(t),
                  ],
                  _Section(
                    'Dernières nouvelles',
                    action: m.notifications.isEmpty
                        ? null
                        : TextButton(
                            onPressed: voirNotifications,
                            child: const Text('Tout voir'),
                          ),
                  ),
                  if (m.notifications.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Vos notifications arriveront ici : cotisations enregistrées, votre tour, changements de votre fiche.',
                          style: TextStyle(color: context.attenue),
                        ),
                      ),
                    )
                  else
                    for (final n in m.notifications.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _CarteNotification(m, n),
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Carte principale : la tontine et l'avancement du tour en cours.
class _CarteHeros extends StatelessWidget {
  const _CarteHeros(this.t);
  final Map<String, Object?> t;

  @override
  Widget build(BuildContext context) {
    final n = t['nb_membres'] as int;
    final montant = t['montant'] as int;
    final courant = t['tour_courant'] as int?;
    final payes = (t['payes_tour_courant'] as int?) ?? 0;
    final solde = (t['solde_tour_courant'] as int?) ?? 0;
    final lancee = t['phase'] != 'CREEE';
    final verses = _tours(t).where((x) => x['etat'] == 'VERSE').length;
    final doux = CarteVerte.doux;
    final (phase, couleurPhase) = switch (t['phase']) {
      'CREEE' => ('Inscriptions', Couleurs.attenteDoux),
      'TERMINEE' => ('Terminée', Couleurs.infoDoux),
      _ => ('En cours', Couleurs.succesDoux),
    };
    return CarteVerte(
      key: Key('tontine-membre-${t['id']}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  lancee
                      ? (courant == null
                            ? 'Tontine terminée'
                            : 'Tour $courant sur $n')
                      : 'Pas encore lancée',
                  style: TextStyle(color: doux, fontWeight: FontWeight.w600),
                ),
              ),
              Etiquette(
                phase,
                couleur: Couleurs.primaireFonce,
                fond: couleurPhase,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            lancee ? francs(solde) : '${francs(montant)} / tour',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            lancee
                ? 'collectés sur ${francs(montant * n)}'
                : '$n membres · cagnotte de ${francs(montant * n)}',
            style: TextStyle(color: doux),
          ),
          if (lancee && courant != null) ...[
            const SizedBox(height: 14),
            BarreProgression(
              part: payes / n,
              couleur: Couleurs.accent,
              fond: Colors.white.withValues(alpha: 0.18),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '$payes/$n',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(' membres ont payé', style: TextStyle(color: doux)),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PuceHeros(Icons.payments_outlined, '${francs(montant)} / tour'),
              _PuceHeros(
                Icons.check_circle_outline_rounded,
                '$verses/$n versés',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PuceHeros extends StatelessWidget {
  const _PuceHeros(this.icone, this.texte);
  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 15, color: Colors.white),
        const SizedBox(width: 5),
        Text(
          texte,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

/// Ma cotisation du tour en cours : payée (avec le reçu) ou attendue.
class _MaCotisation extends StatelessWidget {
  const _MaCotisation(this.t);
  final Map<String, Object?> t;

  @override
  Widget build(BuildContext context) {
    final courant = t['tour_courant'] as int?;
    if (courant == null) return const SizedBox.shrink();
    final tour = _tours(t).firstWhere((x) => x['numero'] == courant);
    final paye = tour['j_ai_paye'] == true;
    final recu = (t['cotisations'] as List)
        .cast<Map<String, Object?>>()
        .where((c) => c['tour'] == courant)
        .firstOrNull;
    final couleur = paye ? context.succes : context.attente;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Pastille(
              paye ? Icons.verified_rounded : Icons.hourglass_top_rounded,
              couleur,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ma cotisation du tour $courant',
                    style: TextStyle(color: context.attenue, fontSize: 13),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    paye ? 'Vous avez payé ce tour' : 'En attente',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: couleur,
                    ),
                  ),
                  Text(
                    paye
                        ? 'Reçu ${codeRecu('${recu?['id'] ?? ''}')} · ${recu?['collecteur'] ?? 'collecteur'}'
                        : 'Remettez ${francs(t['montant'] as int)} à votre collecteur',
                    style: TextStyle(color: context.attenue, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mon tour : mis en avant quand c'est maintenant.
class _MonTour extends StatelessWidget {
  const _MonTour(this.t);
  final Map<String, Object?> t;

  @override
  Widget build(BuildContext context) {
    final mon = t['mon_tour'] as int?;
    final courant = t['tour_courant'] as int?;
    if (mon == null) return const SizedBox.shrink();
    final cagnotte = francs((t['montant'] as int) * (t['nb_membres'] as int));
    final maintenant = mon == courant;
    final passe = courant == null || mon < courant;
    if (maintenant) {
      return Container(
        key: const Key('carte-mon-tour'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: context.attente.withValues(alpha: 0.14),
          border: Border.all(color: context.attente.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Pastille(Icons.emoji_events_rounded, context.attente, taille: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'C\'est votre tour !',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: context.attente,
                    ),
                  ),
                  Text('Vous recevez $cagnotte au tour $mon'),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final reste = passe ? 0 : mon - courant;
    return Card(
      key: const Key('carte-mon-tour'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Pastille(
              passe ? Icons.task_alt_rounded : Icons.flag_rounded,
              passe ? context.succes : context.primaire,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mon tour',
                    style: TextStyle(color: context.attenue, fontSize: 13),
                  ),
                  Text(
                    passe
                        ? 'Cagnotte reçue au tour $mon'
                        : 'Vous recevez $cagnotte au tour $mon',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  if (!passe)
                    Text(
                      reste == 1 ? 'Au prochain tour' : 'Dans $reste tours',
                      style: TextStyle(color: context.attenue, fontSize: 13),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ 2. mes tours
class _MesTours extends StatelessWidget {
  const _MesTours(this.m);
  final EspaceMembre m;

  @override
  Widget build(BuildContext context) {
    final t = m.tontine;
    if (t == null) {
      return const _Vide(
        Icons.calendar_month_outlined,
        'Pas encore de tours',
        'Ils apparaîtront quand vous serez inscrit à une tontine.',
      );
    }
    final tours = _tours(t);
    final montant = t['montant'] as int;
    final payes = tours.where((x) => x['j_ai_paye'] == true).length;
    final cotisations = (t['cotisations'] as List).cast<Map<String, Object?>>();
    return RefreshIndicator(
      onRefresh: m.actualiser,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _EnTete('Mes tours', sousTitre: '${t['nom']}'),
          _ChoixTontine(m),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _Chiffre(
                                'J\'ai cotisé',
                                francs(payes * montant),
                              ),
                            ),
                            Expanded(
                              child: _Chiffre(
                                'Tours payés',
                                '$payes / ${tours.length}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        BarreProgression(
                          part: tours.isEmpty ? 0 : payes / tours.length,
                          couleur: context.succes,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sur ${francs(tours.length * montant)} pour toute la tontine',
                          style: TextStyle(
                            color: context.attenue,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (tours.isEmpty)
                  const _Vide(
                    Icons.hourglass_empty_rounded,
                    'La tontine n\'est pas encore lancée',
                    'L\'ordre des bénéficiaires sera connu au lancement.',
                  )
                else ...[
                  const _Section('Calendrier des tours'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          for (var i = 0; i < tours.length; i++)
                            _EtapeTour(
                              t,
                              tours[i],
                              premier: i == 0,
                              dernier: i == tours.length - 1,
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                if (cotisations.isNotEmpty) ...[
                  const _Section('Mes reçus'),
                  Card(
                    child: Column(
                      children: [
                        for (final c in cotisations.reversed)
                          ListTile(
                            leading: Pastille(
                              Icons.receipt_long_rounded,
                              context.succes,
                              taille: 40,
                            ),
                            title: Text(
                              'Tour ${c['tour']} · ${francs(c['montant'] as int)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text('Reçu par ${c['collecteur']}'),
                            trailing: Text(
                              codeRecu('${c['id']}'),
                              style: TextStyle(
                                fontFamily: 'monospace',
                                color: context.attenue,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Un chiffre clé avec son libellé au-dessus.
class _Chiffre extends StatelessWidget {
  const _Chiffre(this.libelle, this.valeur);
  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(libelle, style: TextStyle(color: context.attenue, fontSize: 12)),
      const SizedBox(height: 2),
      Text(
        valeur,
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
    ],
  );
}

/// Une étape de la frise : pastille, trait vers la suivante, bénéficiaire, état.
class _EtapeTour extends StatelessWidget {
  const _EtapeTour(
    this.t,
    this.tour, {
    required this.premier,
    required this.dernier,
  });
  final Map<String, Object?> t;
  final Map<String, Object?> tour;
  final bool premier;
  final bool dernier;

  @override
  Widget build(BuildContext context) {
    final n = tour['numero'] as int;
    final verse = tour['etat'] == 'VERSE';
    final enCours = n == t['tour_courant'];
    final moi = tour['beneficiaire'] == t['membre'];
    final paye = tour['j_ai_paye'] == true;
    final couleur = verse
        ? context.succes
        : enCours
        ? context.primaire
        : context.bordure;
    final trait = context.bordure;
    return IntrinsicHeight(
      key: Key('tour-${t['id']}-$n'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 56,
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: 2,
                    color: premier ? Colors.transparent : trait,
                  ),
                ),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: verse || enCours ? couleur : context.carte,
                    shape: BoxShape.circle,
                    border: Border.all(color: couleur, width: 2),
                    boxShadow: enCours
                        ? [
                            BoxShadow(
                              color: couleur.withValues(alpha: 0.35),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                  child: Center(
                    child: verse
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          )
                        : Text(
                            '$n',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: enCours ? Colors.white : context.attenue,
                            ),
                          ),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 2,
                    color: dernier ? Colors.transparent : trait,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(0, 6, 16, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: moi
                    ? context.attente.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Avatar('${tour['beneficiaire_nom']}', rayon: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                moi ? 'Vous' : '${tour['beneficiaire_nom']}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (moi) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.star_rounded,
                                size: 18,
                                color: context.attente,
                              ),
                            ],
                          ],
                        ),
                        Text(
                          'Tour $n · ${verse
                              ? 'cagnotte versée'
                              : enCours
                              ? 'en cours'
                              : 'à venir'}',
                          style: TextStyle(
                            color: context.attenue,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (verse || enCours)
                    PastilleEtat(
                      icone: paye
                          ? Icons.check_circle_rounded
                          : Icons.schedule_rounded,
                      texte: paye ? 'Payé' : 'À payer',
                      couleur: paye ? context.succes : context.attente,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ 3. notifications
class _Notifications extends StatefulWidget {
  const _Notifications(this.m);
  final EspaceMembre m;

  @override
  State<_Notifications> createState() => _NotificationsState();
}

class _NotificationsState extends State<_Notifications> {
  GenreNotification? filtre;

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final toutes = [for (final n in m.notifications) (n, m.decrire(n))];
    final vues = [
      for (final x in toutes)
        if (filtre == null || x.$2.genre == filtre) x,
    ];
    // Regroupement par jour : « Aujourd'hui », « Hier », puis la date.
    final groupes =
        <String, List<(Map<String, Object?>, NotificationMembre)>>{};
    for (final x in vues) {
      groupes.putIfAbsent(_jour('${x.$1['recu_le']}'), () => []).add(x);
    }
    return ListView(
      key: const Key('liste-notifications'),
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _EnTete(
          'Notifications',
          sousTitre: m.notifications.isEmpty
              ? 'Rien pour l\'instant'
              : '${m.notifications.length} au total',
          action: _EtatNotifications(m),
        ),
        SizedBox(
          height: 44,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _Filtre('Toutes', filtre == null, () {
                  setState(() => filtre = null);
                }),
                for (final (g, nom) in const [
                  (GenreNotification.cotisation, 'Cotisations'),
                  (GenreNotification.monTour, 'Mon tour'),
                  (GenreNotification.fiche, 'Ma fiche'),
                  (GenreNotification.versement, 'Versements'),
                ])
                  _Filtre(
                    nom,
                    filtre == g,
                    () => setState(() => filtre = g),
                    icone: iconeGenre(g),
                    couleur: context.couleurGenre(g),
                  ),
              ],
            ),
          ),
        ),
        if (vues.isEmpty)
          const _Vide(
            Icons.notifications_none_rounded,
            'Aucune notification',
            'Chaque cotisation enregistrée, votre tour et les changements de votre fiche arrivent ici, même si le téléphone était éteint.',
          ),
        for (final MapEntry(key: jour, value: liste) in groupes.entries)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Section(jour),
                for (final x in liste)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _CarteNotification(m, x.$1),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static String _jour(String iso) {
    final d = DateTime.tryParse(iso) ?? DateTime.now();
    final aujourdhui = DateTime.now();
    final jour = DateTime(d.year, d.month, d.day);
    final ecart = DateTime(
      aujourdhui.year,
      aujourdhui.month,
      aujourdhui.day,
    ).difference(jour).inDays;
    if (ecart == 0) return 'Aujourd\'hui';
    if (ecart == 1) return 'Hier';
    const mois = [
      'janvier', 'février', 'mars', 'avril', 'mai', 'juin', //
      'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre',
    ];
    return '${d.day} ${mois[d.month - 1]} ${d.year}';
  }
}

class _Filtre extends StatelessWidget {
  const _Filtre(
    this.nom,
    this.actif,
    this.surToucher, {
    this.icone,
    this.couleur,
  });
  final String nom;
  final bool actif;
  final VoidCallback surToucher;
  final IconData? icone;
  final Color? couleur;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      label: Text(nom),
      avatar: icone == null
          ? null
          : Icon(icone, size: 16, color: couleur ?? context.primaire),
      selected: actif,
      showCheckmark: false,
      onSelected: (_) => surToucher(),
    ),
  );
}

class _CarteNotification extends StatelessWidget {
  const _CarteNotification(this.m, this.n);
  final EspaceMembre m;
  final Map<String, Object?> n;

  @override
  Widget build(BuildContext context) {
    final d = m.decrire(n);
    final couleur = context.couleurGenre(d.genre);
    final nonLue = n['lue'] != true;
    final heure = DateTime.tryParse('${n['recu_le']}');
    final miseEnAvant = d.genre == GenreNotification.monTour;
    return Card(
      color: miseEnAvant ? context.attente.withValues(alpha: 0.10) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Pastille(iconeGenre(d.genre), couleur),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.titre,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      if (heure != null)
                        Text(
                          '${heure.hour.toString().padLeft(2, '0')}:${heure.minute.toString().padLeft(2, '0')}',
                          style: TextStyle(
                            color: context.attenue,
                            fontSize: 12,
                          ),
                        ),
                      if (nonLue) ...[
                        const SizedBox(width: 6),
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: context.primaire,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(d.texte, style: TextStyle(color: context.attenue)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ 4. profil
class _Profil extends StatelessWidget {
  const _Profil(this.m, this.reglages);
  final EspaceMembre m;
  final Collecte reglages;

  @override
  Widget build(BuildContext context) {
    final infos = (m.tontine?['mes_infos'] as Map?)?.cast<String, Object?>();
    final nom = m.monNom.isEmpty ? 'Membre' : m.monNom;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      children: [
        Center(child: Avatar(nom, rayon: 44, plein: true)),
        const SizedBox(height: 12),
        Text(
          nom,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        Text(
          m.tontines.isEmpty
              ? 'Membre TontiNet'
              : 'Membre de ${m.tontines.map((t) => t['nom']).join(', ')}',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.attenue),
        ),
        const _Section('Ma fiche'),
        Card(
          child: Column(
            children: [
              _LigneProfil(
                Icons.phone_outlined,
                'Téléphone',
                '${infos?['telephone'] ?? m.moi?['telephone'] ?? '—'}',
              ),
              _LigneProfil(
                Icons.fingerprint_rounded,
                'NPI',
                '${infos?['npi'] ?? '—'}',
              ),
              if ('${infos?['quartier'] ?? ''}'.isNotEmpty)
                _LigneProfil(
                  Icons.location_on_outlined,
                  'Quartier',
                  '${infos!['quartier']}',
                ),
              if ('${infos?['profession'] ?? ''}'.isNotEmpty)
                _LigneProfil(
                  Icons.work_outline_rounded,
                  'Profession',
                  '${infos!['profession']}',
                ),
              if ((infos?['age'] as int? ?? 0) > 0)
                _LigneProfil(
                  Icons.cake_outlined,
                  'Âge',
                  '${infos!['age']} ans',
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Une erreur sur votre fiche ? Seul votre collecteur peut la corriger. Les numéros ne sont jamais affichés en entier.',
            style: TextStyle(color: context.attenue, fontSize: 13),
          ),
        ),
        const _Section('Notifications'),
        Card(
          child: ListTile(
            leading: Pastille(
              m.notificationsActives
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_off_rounded,
              m.notificationsActives ? context.succes : context.attenue,
              taille: 40,
            ),
            title: Text(
              m.notificationsActives ? 'Reçues en direct' : 'En pause',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              m.notificationsActives
                  ? 'Connexion chiffrée au service de notifications'
                  : 'Elles arriveront dès le retour du réseau',
            ),
            trailing: IconButton(
              tooltip: 'Actualiser',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: m.actualiser,
            ),
          ),
        ),
        const _Section('Affichage'),
        CarteAffichage(reglages),
        const _Section('Sécurité'),
        Card(
          child: ListTile(
            key: const Key('membre-changer-mot-de-passe'),
            leading: Pastille(
              Icons.lock_outline_rounded,
              context.primaire,
              taille: 40,
            ),
            title: const Text(
              'Changer mon mot de passe',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _EcranMotDePasseMembre(m),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          key: const Key('membre-deconnexion'),
          style: OutlinedButton.styleFrom(foregroundColor: context.alerte),
          onPressed: () => _deconnexion(context),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Se déconnecter'),
        ),
      ],
    );
  }

  Future<void> _deconnexion(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Se déconnecter ?'),
        content: const Text(
          'Vos notifications seront effacées de ce téléphone. Vous pourrez vous reconnecter avec votre numéro et votre mot de passe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            key: const Key('confirmer-deconnexion-membre'),
            style: FilledButton.styleFrom(
              backgroundColor: context.alerte,
              minimumSize: const Size(0, 44),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Se déconnecter'),
          ),
        ],
      ),
    );
    if (ok == true) await m.seDeconnecter();
  }
}

class _LigneProfil extends StatelessWidget {
  const _LigneProfil(this.icone, this.titre, this.valeur);
  final IconData icone;
  final String titre;
  final String valeur;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Pastille(icone, context.primaire, taille: 36),
    title: Text(titre, style: TextStyle(color: context.attenue, fontSize: 13)),
    subtitle: Text(
      valeur,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurface,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _EcranMotDePasseMembre extends StatefulWidget {
  const _EcranMotDePasseMembre(this.m);
  final EspaceMembre m;

  @override
  State<_EcranMotDePasseMembre> createState() => _EcranMotDePasseMembreState();
}

class _EcranMotDePasseMembreState extends State<_EcranMotDePasseMembre> {
  final ancien = TextEditingController();
  final nouveau = TextEditingController();
  final confirmation = TextEditingController();
  String? erreur;
  bool enCours = false;

  @override
  void initState() {
    super.initState();
    for (final c in [ancien, nouveau, confirmation]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [ancien, nouveau, confirmation]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get remplie =>
      ancien.text.isNotEmpty &&
      nouveau.text.length >= 8 &&
      confirmation.text == nouveau.text;

  Future<void> _valider() async {
    setState(() {
      enCours = true;
      erreur = null;
    });
    final e = await widget.m.changerMotDePasse(ancien.text, nouveau.text);
    if (!mounted) return;
    if (e == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Mot de passe changé')));
      Navigator.pop(context);
      return;
    }
    setState(() {
      enCours = false;
      erreur = e;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mot de passe')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ChampMotDePasse(controleur: ancien, libelle: 'Mot de passe actuel'),
        const SizedBox(height: 12),
        ChampMotDePasse(
          controleur: nouveau,
          libelle: 'Nouveau mot de passe',
          aide: '8 caractères au moins',
        ),
        const SizedBox(height: 12),
        ChampMotDePasse(
          controleur: confirmation,
          libelle: 'Confirmez le nouveau mot de passe',
          surValider: remplie ? _valider : null,
        ),
        MessageErreur(erreur),
        FilledButton(
          onPressed: remplie && !enCours ? _valider : null,
          child: enCours
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Text('Enregistrer'),
        ),
      ],
    ),
  );
}
