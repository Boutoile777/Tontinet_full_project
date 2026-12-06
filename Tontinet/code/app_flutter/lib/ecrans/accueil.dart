/// Écran principal du collecteur : le tour en cours et les membres à encaisser.
///
/// Saisie en deux gestes : toucher le nom du membre, confirmer. Le montant est
/// celui de la tontine (RG1), rien à taper. Un reçu avec un code court s'affiche
/// ensuite, à montrer au membre.
library;

import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../modeles.dart';
import '../theme.dart';
import 'communs.dart';
import 'membres.dart';

class EcranAccueil extends StatefulWidget {
  const EcranAccueil(this.c, {super.key});

  final Collecte c;

  @override
  State<EcranAccueil> createState() => _EcranAccueilState();
}

class _EcranAccueilState extends State<EcranAccueil> {
  String recherche = '';

  Collecte get c => widget.c;

  @override
  Widget build(BuildContext context) {
    if (c.tontine == null) return _PremierChargement(c);
    if (c.inscriptionsOuvertes) return _VueInscriptions(c);

    final payes = c.payes;
    final filtre = recherche.toLowerCase();
    final membres =
        c.membres
            .where((m) => nomComplet(m).toLowerCase().contains(filtre))
            .toList()
          ..sort((a, b) => nomComplet(a).compareTo(nomComplet(b)));
    final aEncaisser = membres
        .where((m) => !payes.contains(m['membre']))
        .toList();
    final dejaPayes = membres
        .where((m) => payes.contains(m['membre']))
        .toList();

    return RefreshIndicator(
      onRefresh: () async {
        await c.synchroniser();
        await c.rafraichirTour();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _CarteTour(c),
          if (c.erreur != null) _Message(c.erreur!),
          const SizedBox(height: 16),
          TextField(
            key: const Key('recherche'),
            onChanged: (v) => setState(() => recherche = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Chercher un membre',
            ),
          ),
          const SizedBox(height: 16),
          _Titre('À encaisser', aEncaisser.length, context.primaire),
          if (aEncaisser.isEmpty)
            const _Vide('Tout le monde a payé ce tour. Bravo !')
          else
            for (final m in aEncaisser)
              _LigneMembre(
                nom: nomComplet(m),
                sousTitre: francs(c.montant),
                action: c.tourVerse
                    ? null
                    : () => _confirmer(m['membre'] as String),
              ),
          const SizedBox(height: 16),
          _Titre('Ont payé', dejaPayes.length, context.succes),
          for (final m in dejaPayes)
            _LigneMembre(
              nom: nomComplet(m),
              sousTitre: c.enAttenteDuTour.contains(m['membre'])
                  ? 'Payé · en attente d\'envoi'
                  : 'Payé · reçu par le serveur',
              paye: true,
              enAttente: c.enAttenteDuTour.contains(m['membre']),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmer(String membre) async {
    final nom = c.nomDe(membre);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) =>
          _Confirmation(nom: nom, montant: c.montant, tour: c.tour),
    );
    if (ok != true || !mounted) return;
    final cot = await c.encaisser(membre);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => Recu(cotisation: cot, nom: nom),
    );
  }
}

// ------------------------------------------------------------ carte du tour
class _CarteTour extends StatelessWidget {
  const _CarteTour(this.c);
  final Collecte c;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final beneficiaire = c.beneficiaire;
    final part = c.attendu == 0 ? 0.0 : c.collecte / c.attendu;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Tour précédent',
                  onPressed: c.tour > 1
                      ? () => c.changerTour(c.tour - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        c.nomTontine,
                        style: texte.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        'Tour ${c.tour}${c.tourVerse ? ' · versé' : ''}',
                        style: texte.bodyMedium?.copyWith(
                          color: context.attenue,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Tour suivant',
                  onPressed: c.tour < c.nbTours
                      ? () => c.changerTour(c.tour + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                AnneauTour(
                  part: part,
                  centre: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${c.payes.length}/${c.nbMembres}',
                        key: const Key('progression'),
                        style: texte.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text('membres', style: texte.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        francs(c.collecte),
                        style: texte.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: context.primaire,
                        ),
                      ),
                      Text('sur ${francs(c.attendu)}', style: texte.bodyLarge),
                      const SizedBox(height: 10),
                      if (beneficiaire != null)
                        Row(
                          children: [
                            Icon(
                              Icons.emoji_events_rounded,
                              color: context.attente,
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Bénéficiaire : ${c.nomDe(beneficiaire)}',
                                style: texte.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (c.enAttenteDuTour.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'dont ${c.enAttenteDuTour.length} pas encore envoyée(s)',
                            style: texte.bodySmall?.copyWith(
                              color: context.attente,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('verifier'),
                onPressed: () => c.rafraichirTour(),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  c.etatServeurLe == null
                      ? 'Vérifier au serveur'
                      : 'Serveur vérifié à ${_heure(c.etatServeurLe!)}',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _heure(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

// ------------------------------------------------------------ lignes
class _LigneMembre extends StatelessWidget {
  const _LigneMembre({
    required this.nom,
    required this.sousTitre,
    this.action,
    this.paye = false,
    this.enAttente = false,
  });

  final String nom;
  final String sousTitre;
  final VoidCallback? action;
  final bool paye;
  final bool enAttente;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.carte,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: action,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Avatar(nom, grise: paye && !enAttente),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nom,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(sousTitre, style: TextStyle(color: context.attenue)),
                    ],
                  ),
                ),
                if (paye)
                  Icon(
                    enAttente
                        ? Icons.schedule_rounded
                        : Icons.check_circle_rounded,
                    color: enAttente ? context.attente : context.succes,
                    size: 28,
                  )
                else if (action != null)
                  Icon(
                    Icons.add_circle_rounded,
                    color: context.primaire,
                    size: 34,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte, this.nombre, this.couleur);
  final String texte;
  final int nombre;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 4),
    child: Row(
      children: [
        Text(
          texte,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: couleur.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            '$nombre',
            style: TextStyle(color: couleur, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
}

class _Vide extends StatelessWidget {
  const _Vide(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        Icon(Icons.celebration_rounded, color: context.succes),
        const SizedBox(width: 8),
        Expanded(child: Text(texte)),
      ],
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        Icon(Icons.info_outline_rounded, size: 18, color: context.attenue),
        const SizedBox(width: 6),
        Expanded(
          child: Text(texte, style: TextStyle(color: context.attenue)),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------ confirmation et reçu
class _Confirmation extends StatelessWidget {
  const _Confirmation({
    required this.nom,
    required this.montant,
    required this.tour,
  });
  final String nom;
  final int montant;
  final int tour;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Avatar(nom, rayon: 36),
            const SizedBox(height: 12),
            Text(
              'Espèces reçues de $nom ?',
              style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 4),
            Text(
              francs(montant),
              style: texte.displaySmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.primaire,
              ),
            ),
            Text('Tour $tour', style: texte.bodyLarge),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('confirmer'),
              onPressed: () => Navigator.pop(context, true),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Confirmer'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Reçu affiché après la saisie, à montrer au membre.
class Recu extends StatelessWidget {
  const Recu({super.key, required this.cotisation, required this.nom});
  final Cotisation cotisation;
  final String nom;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return Dialog(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.4, end: 1),
              duration: const Duration(milliseconds: 500),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Icon(
                Icons.check_circle_rounded,
                color: context.succes,
                size: 84,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Payé, cotisation enregistrée',
              style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '$nom · ${francs(cotisation.montant)} · tour ${cotisation.tour}',
              style: texte.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: context.carte,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text('Code du reçu', style: texte.bodySmall),
                  Text(
                    codeRecu(cotisation.id),
                    key: const Key('code-recu'),
                    style: texte.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Gardée sur le téléphone : elle part au serveur dès que le réseau le permet.',
              style: texte.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('terminer'),
              onPressed: () => Navigator.pop(context),
              child: const Text('Terminé'),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ premier lancement
class _PremierChargement extends StatelessWidget {
  const _PremierChargement(this.c);
  final Collecte c;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.groups_rounded, size: 88, color: context.primaire),
            const SizedBox(height: 12),
            Text(
              'Bienvenue, ${c.collecteur}',
              style: texte.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Récupérez une fois la liste des membres de « ${c.tontineId} ». '
              'Ensuite, vous pourrez encaisser même sans réseau.',
              textAlign: TextAlign.center,
              style: texte.bodyLarge,
            ),
            if (c.erreur != null) _Message(c.erreur!),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('charger'),
              onPressed: c.chargement ? null : c.chargerTontine,
              icon: c.chargement
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Icon(Icons.download_rounded),
              label: const Text('Charger la tontine'),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ tontine pas encore lancée
/// Avant le lancement, le collecteur inscrit les participants (même sans
/// réseau). Les cotisations commencent quand l'organisatrice lance la tontine.
class _VueInscriptions extends StatelessWidget {
  const _VueInscriptions(this.c);
  final Collecte c;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final inscrits = [...c.membres]
      ..sort((a, b) => nomComplet(a).compareTo(nomComplet(b)));
    final enAttente = c.fichesEnAttente;
    final complet = c.placesRestantes == 0;
    return RefreshIndicator(
      onRefresh: () async {
        await c.synchroniser();
        await c.chargerTontine(silencieux: true);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Text(
                    c.nomTontine,
                    style: texte.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    'Inscriptions en cours · ${francs(c.montant)} par tour',
                    style: texte.bodyMedium?.copyWith(color: context.attenue),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      AnneauTour(
                        part: c.nbMembres == 0
                            ? 0
                            : inscrits.length / c.nbMembres,
                        centre: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${inscrits.length}/${c.nbMembres}',
                              key: const Key('inscrits'),
                              style: texte.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text('inscrits', style: texte.bodySmall),
                          ],
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              complet
                                  ? 'Tontine complète'
                                  : '${c.placesRestantes} place(s) restante(s)',
                              style: texte.titleLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: complet
                                    ? context.succes
                                    : Theme.of(context).colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              complet
                                  ? 'L\'organisatrice peut lancer la tontine.'
                                  : 'Les cotisations commenceront quand l\'organisatrice lancera la tontine.',
                              style: texte.bodyMedium?.copyWith(
                                color: context.attenue,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('inscrire-accueil'),
            onPressed: complet ? null : () => ouvrirFiche(context, c),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Inscrire un participant'),
          ),
          const SizedBox(height: 20),
          _Titre('Inscrits', inscrits.length, context.succes),
          if (inscrits.isEmpty)
            const _Vide('Personne pour l\'instant. Commencez votre tournée !'),
          for (final m in inscrits)
            _LigneMembre(
              nom: nomComplet(m),
              sousTitre: [
                if ((m['age'] as int? ?? 0) > 0) '${m['age']} ans',
                if (m['telephone'] != null) '${m['telephone']}',
                if (enAttente.contains(m['membre'])) 'en attente d\'envoi',
              ].join(' · '),
              paye: true,
              enAttente: enAttente.contains(m['membre']),
              action: () => ouvrirFiche(context, c, membre: m),
            ),
        ],
      ),
    );
  }
}
