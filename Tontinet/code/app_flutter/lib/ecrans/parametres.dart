/// Compte du collecteur : profil, affichage, aide, synchronisation.
///
/// Le collecteur règle ce qui le concerne : son profil, l'apparence de
/// l'application, et il peut signaler un problème à l'organisatrice. Il ne
/// voit ni ne change l'adresse du service (fixée à la construction de
/// l'application) et ne tranche pas les conflits : c'est le rôle de
/// l'organisatrice.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../modeles.dart';
import '../theme.dart';
import 'communs.dart';
import 'connexion.dart';

class EcranParametres extends StatelessWidget {
  const EcranParametres(this.c, {super.key});

  final Collecte c;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final texte = Theme.of(context).textTheme;
        final conflits = c.fichesEnConflit.length;
        final horsLigne = c.etatReseau == EtatReseau.horsLigne;
        return Scaffold(
          appBar: AppBar(title: const Text('Mon compte')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // ------------------------------------------------ en-tête
              Column(
                children: [
                  Avatar(c.nomCollecteur, rayon: 40, plein: true),
                  const SizedBox(height: 12),
                  Text(
                    c.nomCollecteur,
                    key: const Key('nom-collecteur'),
                    textAlign: TextAlign.center,
                    style: texte.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    'Collecteur · ${c.mesTontines.length} tontine(s)',
                    style: texte.bodyMedium?.copyWith(color: context.attenue),
                  ),
                ],
              ),

              // ------------------------------------------------ compte
              const _Groupe('Compte'),
              _Carte([
                _Ligne(
                  cle: 'modifier-profil',
                  icone: Icons.person_outline_rounded,
                  titre: 'Mon profil',
                  valeur: c.profilTelephone.isEmpty ? null : c.profilTelephone,
                  onTap: () => _ouvrir(context, _EcranProfil(c)),
                ),
                _Ligne(
                  icone: Icons.mail_outline_rounded,
                  titre: 'E-mail',
                  valeur: c.collecteur,
                ),
                _Ligne(
                  cle: 'changer-mot-de-passe',
                  icone: Icons.lock_outline_rounded,
                  titre: 'Changer mon mot de passe',
                  onTap: () => _ouvrir(
                    context,
                    EcranNouveauMotDePasse(c, obligatoire: false),
                  ),
                ),
              ]),

              // ------------------------------------------------ affichage
              const _Groupe('Affichage'),
              CarteAffichage(c),

              // ------------------------------------------------ aide
              const _Groupe('Aide'),
              _Carte([
                _Ligne(
                  cle: 'signaler-conflit',
                  icone: Icons.flag_outlined,
                  titre: 'Signaler un conflit',
                  sousTitre: 'L\'organisatrice tranche',
                  pastille: conflits > 0 ? '$conflits' : null,
                  onTap: c.tontine == null
                      ? null
                      : () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => FeuilleSignalement(c),
                        ),
                ),
                _Ligne(
                  cle: 'mes-signalements',
                  icone: Icons.outbox_outlined,
                  titre: 'Mes signalements',
                  valeur: '${c.signalements.length}',
                  onTap: () => _ouvrir(context, _EcranSignalements(c)),
                ),
              ]),

              // ------------------------------------------------ envoi
              const _Groupe('Synchronisation'),
              _Carte([
                _Ligne(
                  icone: horsLigne
                      ? Icons.cloud_off_outlined
                      : Icons.cloud_done_outlined,
                  couleurIcone: horsLigne ? context.alerte : context.succes,
                  titre: horsLigne ? 'Hors ligne' : 'Connecté',
                  sousTitre: 'Connexion chiffrée (HTTPS)',
                ),
                _Ligne(
                  cle: 'envoyer-maintenant',
                  icone: Icons.sync_rounded,
                  titre: 'Envoyer maintenant',
                  valeur: c.enAttente == 0
                      ? 'rien en attente'
                      : '${c.enAttente} en attente',
                  onTap: c.enAttente == 0 ? null : () => c.synchroniser(),
                ),
              ]),

              const SizedBox(height: 24),
              _Carte([
                ListTile(
                  key: const Key('se-deconnecter'),
                  minTileHeight: 60,
                  leading: Pastille(
                    Icons.logout_rounded,
                    context.alerte,
                    taille: 36,
                  ),
                  title: Text(
                    'Se déconnecter',
                    style: TextStyle(
                      color: context.alerte,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () => _deconnecter(context, c),
                ),
              ]),
              const SizedBox(height: 24),
              Text(
                'TontiNet · application du collecteur\n'
                'Tontines et comptes sont gérés par l\'organisatrice.',
                textAlign: TextAlign.center,
                style: texte.bodySmall?.copyWith(color: context.attenue),
              ),
            ],
          ),
        );
      },
    );
  }
}

const _nomsThemes = {
  ModeTheme.systeme: 'Automatique',
  ModeTheme.clair: 'Clair',
  ModeTheme.sombre: 'Sombre',
};

/// Déconnexion, avec confirmation. S'il reste des saisies à envoyer, on le dit :
/// elles restent sur le téléphone et partiront à la prochaine connexion.
Future<void> _deconnecter(BuildContext context, Collecte c) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Se déconnecter ?'),
      content: Text(
        c.enAttente == 0
            ? 'Il faudra votre adresse e-mail et votre mot de passe pour revenir.'
            : '${c.enAttente} saisie(s) pas encore envoyée(s). Elles restent sur le téléphone '
                  'et partiront quand vous vous reconnecterez.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annuler'),
        ),
        TextButton(
          key: const Key('confirmer-deconnexion'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            'Se déconnecter',
            style: TextStyle(color: context.alerte),
          ),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  Navigator.of(context).popUntil((r) => r.isFirst);
  await c.seDeconnecter();
}

void _ouvrir(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

/// Titre d'un groupe de réglages.
class _Groupe extends StatelessWidget {
  const _Groupe(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
    child: Text(
      texte.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w700,
        color: context.attenue,
      ),
    ),
  );
}

/// Un groupe : une carte, des lignes séparées par un trait fin.
class _Carte extends StatelessWidget {
  const _Carte(this.lignes);
  final List<Widget> lignes;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < lignes.length; i++) ...[
          if (i > 0) Divider(height: 1, indent: 68, color: context.bordure),
          lignes[i],
        ],
      ],
    ),
  );
}

/// Une ligne de réglage : icône, titre, valeur actuelle à droite, chevron si
/// elle ouvre quelque chose.
class _Ligne extends StatelessWidget {
  const _Ligne({
    required this.icone,
    required this.titre,
    this.cle,
    this.sousTitre,
    this.valeur,
    this.pastille,
    this.fin,
    this.couleurIcone,
    this.onTap,
  });

  final IconData icone;
  final String titre;
  final String? cle;
  final String? sousTitre;
  final String? valeur;
  final String? pastille;
  final Widget? fin;
  final Color? couleurIcone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    key: cle == null ? null : Key(cle!),
    minTileHeight: 60,
    leading: Pastille(icone, couleurIcone ?? context.primaire, taille: 36),
    title: Text(titre, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: sousTitre == null ? null : Text(sousTitre!),
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (valeur != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: Text(
              valeur!,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.attenue),
            ),
          ),
        if (pastille != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: context.alerte,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              pastille!,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ?fin,
        if (fin == null && onTap != null)
          Icon(Icons.chevron_right_rounded, color: context.attenue),
      ],
    ),
  );
}

// ------------------------------------------------------------ choix (thème, taille)
/// Réglages d'affichage (thème, taille du texte, gras). Ils appartiennent au
/// téléphone, pas au compte : les mêmes pour l'espace collecteur et l'espace membre.
class CarteAffichage extends StatelessWidget {
  const CarteAffichage(this.c, {super.key});
  final Collecte c;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => _Carte([
      _Ligne(
        cle: 'reglage-theme',
        icone: Icons.contrast_rounded,
        titre: 'Thème',
        valeur: _nomsThemes[c.modeTheme],
        onTap: () => _ouvrir(
          context,
          _EcranChoix<ModeTheme>(
            c: c,
            titre: 'Thème',
            choix: _nomsThemes,
            actuel: () => c.modeTheme,
            choisir: c.choisirTheme,
          ),
        ),
      ),
      _Ligne(
        cle: 'reglage-taille',
        icone: Icons.format_size_rounded,
        titre: 'Taille du texte',
        valeur: taillesTexte.entries
            .firstWhere(
              (e) => e.value == c.tailleTexte,
              orElse: () => taillesTexte.entries.first,
            )
            .key,
        onTap: () => _ouvrir(
          context,
          _EcranChoix<double>(
            c: c,
            titre: 'Taille du texte',
            choix: {for (final e in taillesTexte.entries) e.value: e.key},
            actuel: () => c.tailleTexte,
            choisir: c.choisirTailleTexte,
            apercu: true,
          ),
        ),
      ),
      _Ligne(
        cle: 'choix-gras',
        icone: Icons.format_bold_rounded,
        titre: 'Texte en gras',
        sousTitre: 'Plus lisible en plein soleil',
        fin: Switch(value: c.texteGras, onChanged: c.choisirTexteGras),
        onTap: () => c.choisirTexteGras(!c.texteGras),
      ),
    ]),
  );
}

class _EcranChoix<T> extends StatelessWidget {
  const _EcranChoix({
    required this.c,
    required this.titre,
    required this.choix,
    required this.actuel,
    required this.choisir,
    this.apercu = false,
  });

  final Collecte c;
  final String titre;
  final Map<T, String> choix;
  final T Function() actuel;
  final void Function(T) choisir;
  final bool apercu;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: Text(titre)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Carte([
            for (final e in choix.entries)
              ListTile(
                minTileHeight: 60,
                title: Text(
                  e.value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: e.key == actuel()
                    ? Icon(Icons.check_rounded, color: context.primaire)
                    : null,
                onTap: () => choisir(e.key),
              ),
          ]),
          if (apercu) ...[
            const _Groupe('Aperçu'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Fatou a payé ${francs(2000)} pour le tour 3.'),
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------ profil
class _EcranProfil extends StatefulWidget {
  const _EcranProfil(this.c);
  final Collecte c;

  @override
  State<_EcranProfil> createState() => _EcranProfilState();
}

class _EcranProfilState extends State<_EcranProfil> {
  late final prenom = TextEditingController(text: widget.c.profilPrenom);
  late final nom = TextEditingController(text: widget.c.profilNom);
  late final tel = TextEditingController(text: widget.c.profilTelephone);

  @override
  void dispose() {
    for (final x in [prenom, nom, tel]) {
      x.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mon profil')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          key: const Key('profil-prenom'),
          controller: prenom,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Prénom'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('profil-nom'),
          controller: nom,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nom'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: tel,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
          ],
          decoration: const InputDecoration(labelText: 'Téléphone'),
        ),
        const SizedBox(height: 12),
        Text(
          'Adresse e-mail « ${widget.c.collecteur} » : c\'est votre identifiant, enregistré par l\'organisatrice ; elle seule peut la changer.',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 24),
        FilledButton(
          key: const Key('enregistrer-profil'),
          onPressed: () async {
            await widget.c.modifierProfil(
              prenom: prenom.text.trim(),
              nom: nom.text.trim(),
              telephone: tel.text.trim(),
            );
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Enregistrer'),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------ mes signalements
class _EcranSignalements extends StatelessWidget {
  const _EcranSignalements(this.c);
  final Collecte c;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Mes signalements')),
      body: c.signalements.isEmpty
          ? Center(
              child: Text(
                'Aucun signalement.',
                style: TextStyle(color: context.attenue),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _Carte([
                  for (final s in c.signalements)
                    ListTile(
                      leading: Icon(
                        switch (s.etat) {
                          EtatCotisation.enAttente => Icons.schedule_rounded,
                          EtatCotisation.synchronisee =>
                            Icons.check_circle_rounded,
                          EtatCotisation.rejetee => Icons.error_rounded,
                        },
                        color: switch (s.etat) {
                          EtatCotisation.enAttente => context.attente,
                          EtatCotisation.synchronisee => context.succes,
                          EtatCotisation.rejetee => context.alerte,
                        },
                      ),
                      title: Text(s.message),
                      subtitle: Text(
                        [
                          if (s.membre.isNotEmpty) c.nomDe(s.membre),
                          switch (s.etat) {
                            EtatCotisation.enAttente => 'en attente d\'envoi',
                            EtatCotisation.synchronisee =>
                              'reçu par l\'organisatrice',
                            EtatCotisation.rejetee => 'refusé : ${s.motif}',
                          },
                        ].join(' · '),
                      ),
                    ),
                ]),
              ],
            ),
    ),
  );
}

// ------------------------------------------------------------ signalement
/// Feuille « Signaler un conflit » : choisir le membre concerné (les fiches en
/// conflit d'abord) et décrire le problème pour l'organisatrice.
class FeuilleSignalement extends StatefulWidget {
  const FeuilleSignalement(this.c, {super.key, this.membre});
  final Collecte c;
  final String? membre;

  @override
  State<FeuilleSignalement> createState() => _FeuilleSignalementState();
}

class _FeuilleSignalementState extends State<FeuilleSignalement> {
  late String? membre = widget.membre;
  final message = TextEditingController();

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final enConflit = c.fichesEnConflit;
    final membres = [...c.membres]
      ..sort((a, b) {
        final ca = enConflit.contains(a['membre']) ? 0 : 1;
        final cb = enConflit.contains(b['membre']) ? 0 : 1;
        return ca != cb ? ca - cb : nomComplet(a).compareTo(nomComplet(b));
      });
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Signaler un conflit',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(
            'Le message part à l\'organisatrice de « ${c.nomTontine} ». C\'est elle qui tranche.',
            style: TextStyle(color: context.attenue),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: const Key('signalement-membre'),
            initialValue: membre,
            isExpanded: true, // un nom long s'abrège au lieu de déborder
            decoration: const InputDecoration(
              labelText: 'Membre concerné (facultatif)',
              prefixIcon: Icon(Icons.person_rounded),
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Aucun en particulier'),
              ),
              for (final m in membres)
                DropdownMenuItem(
                  value: m['membre'] as String,
                  child: Text(
                    '${enConflit.contains(m['membre']) ? '⚠ ' : ''}${nomComplet(m)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => setState(() => membre = v),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('signalement-message'),
            controller: message,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Que se passe-t-il ?',
              hintText:
                  'Ex. : Awa m\'a donné le 0197…, Yao a noté un autre numéro.',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('envoyer-signalement'),
            onPressed: message.text.trim().isEmpty
                ? null
                : () async {
                    await c.signaler(
                      message: message.text.trim(),
                      membre: membre ?? '',
                    );
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Signalement gardé sur le téléphone : il part dès que possible.',
                        ),
                      ),
                    );
                  },
            icon: const Icon(Icons.send_rounded),
            label: const Text('Envoyer à l\'organisatrice'),
          ),
        ],
      ),
    );
  }
}
