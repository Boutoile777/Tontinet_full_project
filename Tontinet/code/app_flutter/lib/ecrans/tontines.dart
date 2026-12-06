/// Tontines dont le collecteur a la charge : passer de l'une à l'autre (même
/// hors connexion, tout est en cache) et en ajouter une.
library;

import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../theme.dart';

/// Nom et couleur d'une phase, selon le thème.
(String, Color)? _phase(BuildContext context, Object? phase) => switch (phase) {
  'CREEE' => ('Inscriptions', context.attente),
  'LANCEE' => ('En cours', context.succes),
  'TERMINEE' => ('Terminée', Colors.grey),
  _ => null,
};

class EcranTontines extends StatelessWidget {
  const EcranTontines(this.c, {super.key, this.surChoix});

  final Collecte c;

  /// Appelé après un changement de tontine (revenir à l'onglet Collecte).
  final VoidCallback? surChoix;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null, // plusieurs onglets ont un bouton flottant
        key: const Key('ajouter-tontine'),
        onPressed: () => _ajouter(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Ajouter'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          Text(
            'Mes tontines',
            style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(
            'Touchez une tontine pour y travailler.',
            style: texte.bodyMedium?.copyWith(color: context.attenue),
          ),
          const SizedBox(height: 12),
          if (c.mesTontines.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Aucune tontine pour l\'instant. Ajoutez-en une.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final t in c.mesTontines)
            _CarteTontine(c, t, surChoix: surChoix),
        ],
      ),
    );
  }

  Future<void> _ajouter(BuildContext context) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AjoutTontine(c),
    );
    if (id == null || !context.mounted) return;
    final ok = await c.ajouterTontine(id);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Tontine ajoutée.'
              : 'Impossible de charger « $id » : réseau ou identifiant.',
        ),
      ),
    );
    if (ok) surChoix?.call();
  }
}

class _CarteTontine extends StatelessWidget {
  const _CarteTontine(this.c, this.t, {this.surChoix});
  final Collecte c;
  final Map<String, Object?> t;
  final VoidCallback? surChoix;

  @override
  Widget build(BuildContext context) {
    final id = t['id'] as String;
    final active = id == c.tontineId;
    final (phase, couleur) =
        _phase(context, t['phase']) ?? ('${t['phase']}', Colors.grey);
    final nbMembres = (t['membres'] as List?)?.length ?? 0;
    final enAttente =
        c.cotisations
            .where((x) => x.tontine == id && x.etat.code == 'en_attente')
            .length +
        c.modifications
            .where((m) => m.tontine == id && m.etat.code == 'en_attente')
            .length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: active
            ? context.primaire.withValues(alpha: 0.08)
            : context.carte,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide.none,
        ),
        child: InkWell(
          key: Key('tontine-$id'),
          borderRadius: BorderRadius.circular(20),
          onTap: () async {
            await c.changerTontine(id);
            surChoix?.call();
          },
          onLongPress: active ? null : () => _retirer(context, id),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: couleur.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(Icons.groups_rounded, color: couleur, size: 30),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${t['nom']}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${francs(t['montant'] as int? ?? 0)} · $nbMembres membres · tour ${t['tour_courant'] ?? '-'}',
                        style: TextStyle(color: context.attenue),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _Etiquette(phase, couleur),
                          if (enAttente > 0)
                            _Etiquette(
                              '$enAttente en attente',
                              context.attente,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (active)
                  Icon(
                    Icons.check_circle_rounded,
                    color: context.primaire,
                    size: 28,
                  )
                else
                  Icon(Icons.chevron_right_rounded, color: context.attenue),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _retirer(BuildContext context, String id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Retirer « ${t['nom']} » ?'),
        content: const Text(
          'Elle disparaît de cette liste. Les saisies en attente seront quand même envoyées.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (ok == true) await c.retirerTontine(id);
  }
}

class _Etiquette extends StatelessWidget {
  const _Etiquette(this.texte, this.couleur);
  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: couleur.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      texte,
      style: TextStyle(
        color: couleur,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
    ),
  );
}

/// Choisir une tontine parmi celles du serveur, ou saisir son identifiant.
class _AjoutTontine extends StatefulWidget {
  const _AjoutTontine(this.c);
  final Collecte c;

  @override
  State<_AjoutTontine> createState() => _AjoutTontineState();
}

class _AjoutTontineState extends State<_AjoutTontine> {
  final champ = TextEditingController();
  late final Future<List<Map<String, Object?>>> liste = widget.c
      .tontinesDuServeur();

  @override
  void dispose() {
    champ.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mes = widget.c.mesTontines.map((t) => t['id']).toSet();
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
            'Ajouter une tontine',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          FutureBuilder(
            future: liste,
            builder: (context, s) {
              if (s.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (s.hasError) {
                return const Text(
                  'Serveur injoignable : saisissez l\'identifiant de la tontine.',
                );
              }
              final autres = s.data!
                  .where((t) => !mes.contains(t['id']))
                  .toList();
              if (autres.isEmpty) {
                return const Text(
                  'Toutes les tontines du serveur sont déjà dans votre liste.',
                );
              }
              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final t in autres)
                      ListTile(
                        leading: const Icon(Icons.groups_outlined),
                        title: Text('${t['nom']}'),
                        subtitle: Text(
                          '${t['id']} · ${_phase(context, t['phase'])?.$1 ?? t['phase']}',
                        ),
                        onTap: () => Navigator.pop(context, t['id'] as String),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: champ,
            decoration: const InputDecoration(
              labelText: 'Identifiant de la tontine',
              prefixIcon: Icon(Icons.tag_rounded),
            ),
            onSubmitted: (v) =>
                v.trim().isEmpty ? null : Navigator.pop(context, v.trim()),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => champ.text.trim().isEmpty
                ? null
                : Navigator.pop(context, champ.text.trim()),
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
  }
}
