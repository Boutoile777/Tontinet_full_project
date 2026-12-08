/// Journal : ce qui attend, ce qui est parti, ce qui a été refusé (file d'envoi, TP6 q5).
library;

import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../modeles.dart';
import '../theme.dart';
import 'communs.dart';

class EcranJournal extends StatelessWidget {
  const EcranJournal(this.c, {super.key});

  final Collecte c;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final attente = c.cotisations
        .where((x) => x.etat == EtatCotisation.enAttente)
        .toList();
    final rejetees = c.cotisations
        .where((x) => x.etat == EtatCotisation.rejetee)
        .toList();
    final envoyees = c.cotisations
        .where((x) => x.etat == EtatCotisation.synchronisee)
        .toList();
    final fiches = c.modifications;
    final bilan = c.synchro?.dernierBilan;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${attente.length}',
                  key: const Key('nombre-attente'),
                  style: texte.displayMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: attente.isEmpty ? context.succes : context.attente,
                  ),
                ),
                Text(
                  attente.length <= 1
                      ? 'cotisation en attente d\'envoi'
                      : 'cotisations en attente d\'envoi',
                  style: texte.titleMedium,
                ),
                if (c.enAttente > attente.length)
                  Text(
                    '+ ${c.enAttente - attente.length} fiche(s) ou signalement(s)',
                    style: texte.bodyMedium?.copyWith(color: context.attente),
                  ),
                const SizedBox(height: 6),
                Text(switch (c.etatReseau) {
                  EtatReseau.horsLigne =>
                    'Le serveur ne répond pas (${bilan?.interruption ?? 'réseau'}). '
                        'Nouvel essai automatique dans ${c.secondesAvantEssai} s.',
                  EtatReseau.envoi => 'Envoi en cours…',
                  EtatReseau.aJour =>
                    bilan == null
                        ? 'Rien à envoyer.'
                        : 'Dernier envoi : $bilan.',
                }, style: texte.bodyMedium?.copyWith(color: context.attenue)),
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: const Key('envoyer'),
                  onPressed: c.enAttente == 0 || (c.synchro?.enCours ?? false)
                      ? null
                      : () => c.synchroniser(),
                  icon: const Icon(Icons.cloud_upload_rounded),
                  label: const Text('Envoyer maintenant'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (attente.isNotEmpty) ...[
          const _Section('En attente'),
          for (final x in attente) _Ligne(c, x),
        ],
        if (rejetees.isNotEmpty) ...[
          const _Section('Refusées par le serveur'),
          for (final x in rejetees) _Ligne(c, x),
        ],
        if (envoyees.isNotEmpty) ...[
          const _Section('Envoyées'),
          for (final x in envoyees) _Ligne(c, x),
        ],
        if (fiches.isNotEmpty) ...[
          const _Section('Fiches des membres'),
          for (final m in fiches) _LigneFiche(m),
        ],
        if (c.cotisations.isEmpty && fiches.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Aucune cotisation saisie sur ce téléphone.',
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Text(
      texte,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
    ),
  );
}

class _Ligne extends StatelessWidget {
  const _Ligne(this.c, this.x);
  final Collecte c;
  final Cotisation x;

  @override
  Widget build(BuildContext context) {
    final nom = c.nomDe(x.membre);
    final pastille = switch (x.etat) {
      EtatCotisation.enAttente => PastilleEtat(
        icone: Icons.schedule_rounded,
        texte: 'en attente',
        couleur: context.attente,
      ),
      EtatCotisation.synchronisee => PastilleEtat(
        icone: Icons.check_circle_rounded,
        texte: x.doublon ? 'envoyée (renvoi reconnu)' : 'envoyée',
        couleur: context.succes,
      ),
      EtatCotisation.rejetee => PastilleEtat(
        icone: Icons.error_rounded,
        texte: 'refusée',
        couleur: context.alerte,
      ),
    };
    final heure = DateTime.tryParse(x.creeLe);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.carte,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: context.bordure),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(nom, rayon: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$nom · ${francs(x.montant)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Tour ${x.tour} · reçu ${codeRecu(x.id)}'
                      '${heure == null ? '' : ' · ${heure.hour.toString().padLeft(2, '0')}:${heure.minute.toString().padLeft(2, '0')}'}',
                      style: TextStyle(color: context.attenue),
                    ),
                    if (x.etat == EtatCotisation.rejetee && x.motif != null)
                      Text(x.motif!, style: TextStyle(color: context.alerte)),
                    const SizedBox(height: 6),
                    pastille,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LigneFiche extends StatelessWidget {
  const _LigneFiche(this.m);
  final ModificationFiche m;

  @override
  Widget build(BuildContext context) {
    final nom = m.prenom.isEmpty ? m.nom : '${m.prenom} ${m.nom}';
    final pastille = switch (m.etat) {
      EtatCotisation.enAttente => PastilleEtat(
        icone: Icons.schedule_rounded,
        texte: 'en attente',
        couleur: context.attente,
      ),
      EtatCotisation.synchronisee =>
        m.enConflit
            ? PastilleEtat(
                icone: Icons.warning_amber_rounded,
                texte: 'envoyée · en conflit',
                couleur: context.alerte,
              )
            : PastilleEtat(
                icone: Icons.check_circle_rounded,
                texte: 'envoyée',
                couleur: context.succes,
              ),
      EtatCotisation.rejetee => PastilleEtat(
        icone: Icons.error_rounded,
        texte: 'refusée',
        couleur: context.alerte,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: context.carte,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: context.bordure),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Avatar(nom, rayon: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m.inscription ? 'Inscription' : 'Fiche'} · $nom',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        if (m.age > 0) '${m.age} ans',
                        if (m.telephone != null) 'nouveau numéro',
                        m.tontine,
                      ].join(' · '),
                      style: TextStyle(color: context.attenue),
                    ),
                    if (m.motif != null)
                      Text(
                        m.motif!,
                        style: TextStyle(
                          color: m.etat == EtatCotisation.rejetee
                              ? context.alerte
                              : context.attenue,
                        ),
                      ),
                    const SizedBox(height: 6),
                    pastille,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
