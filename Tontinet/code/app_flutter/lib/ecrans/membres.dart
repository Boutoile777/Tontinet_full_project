/// Participants de la tontine : consulter et modifier leur fiche (nom, prénom,
/// âge, téléphone), même hors connexion.
///
/// Le numéro de téléphone n'est jamais affiché en entier (RG7) : le serveur ne
/// renvoie qu'un numéro masqué. Pour le changer, le collecteur saisit le
/// nouveau numéro ; sinon il reste inchangé.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../modeles.dart';
import '../theme.dart';
import 'inscription.dart';
import 'parametres.dart';

class EcranMembres extends StatefulWidget {
  const EcranMembres(this.c, {super.key});

  final Collecte c;

  @override
  State<EcranMembres> createState() => _EcranMembresState();
}

class _EcranMembresState extends State<EcranMembres> {
  String recherche = '';

  Collecte get c => widget.c;

  @override
  Widget build(BuildContext context) {
    if (c.tontine == null) {
      return const Center(
        child: Text('Chargez d\'abord une tontine (onglet Tontines).'),
      );
    }
    final texte = Theme.of(context).textTheme;
    final filtre = recherche.toLowerCase();
    final membres =
        c.membres
            .where((m) => nomComplet(m).toLowerCase().contains(filtre))
            .toList()
          ..sort((a, b) => nomComplet(a).compareTo(nomComplet(b)));
    final enAttente = c.fichesEnAttente;
    final enConflit = c.fichesEnConflit;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: c.inscriptionsOuvertes && c.placesRestantes > 0
          ? FloatingActionButton.extended(
              heroTag: null, // plusieurs onglets ont un bouton flottant
              key: const Key('inscrire'),
              onPressed: () => ouvrirFiche(context, c),
              icon: const Icon(Icons.person_add_rounded),
              label: const Text('Inscrire'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        children: [
          Text(
            '${c.membres.length} participant(s) · ${c.nomTontine}',
            style: texte.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (!c.inscriptionsOuvertes)
            Text(
              'Tontine lancée : les inscriptions sont fermées, les fiches restent modifiables.',
              style: texte.bodySmall?.copyWith(color: context.attenue),
            ),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => recherche = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Chercher un participant',
            ),
          ),
          const SizedBox(height: 12),
          for (final m in membres)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: context.carte,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: context.bordure),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => ouvrirFiche(context, c, membre: m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Avatar(nomComplet(m)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nomComplet(m),
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [
                                  if ((m['age'] as int? ?? 0) > 0)
                                    '${m['age']} ans',
                                  if ((m['profession'] as String? ?? '')
                                      .isNotEmpty)
                                    '${m['profession']}',
                                  if ((m['quartier'] as String? ?? '')
                                      .isNotEmpty)
                                    '${m['quartier']}',
                                  if (m['telephone'] != null)
                                    '${m['telephone']}',
                                ].join(' · '),
                                style: TextStyle(color: context.attenue),
                              ),
                            ],
                          ),
                        ),
                        if (c.aSigne(m))
                          Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Tooltip(
                              message: 'Règlement signé',
                              child: Icon(
                                Icons.draw_rounded,
                                color: context.succes,
                                size: 20,
                              ),
                            ),
                          ),
                        if (enAttente.contains(m['membre']))
                          Tooltip(
                            message: 'Modification pas encore envoyée',
                            child: Icon(
                              Icons.schedule_rounded,
                              color: context.attente,
                            ),
                          )
                        else if (enConflit.contains(m['membre']))
                          Tooltip(
                            message: 'Modifiée ailleurs en même temps : l\'organisatrice tranchera',
                            child: Icon(
                              Icons.warning_amber_rounded,
                              color: context.alerte,
                            ),
                          )
                        else
                          Icon(
                            Icons.chevron_right_rounded,
                            color: context.attenue,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Feuille de saisie d'une fiche : modification si [membre] est fourni,
/// inscription sinon.
Future<void> ouvrirFiche(
  BuildContext context,
  Collecte c, {
  Map<String, Object?>? membre,
}) async {
  // Nouveau membre : parcours complet (identité, règlement, signature).
  final enregistre = membre == null
      ? await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => EcranInscription(c)),
        )
      : await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          builder: (_) => FicheMembre(c: c, membre: membre),
        );
  if (enregistre == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          c.etatReseau == EtatReseau.horsLigne
              ? 'Fiche gardée sur le téléphone : envoi au retour du réseau.'
              : (membre == null
                    ? 'Inscription enregistrée, règlement signé.'
                    : 'Fiche enregistrée.'),
        ),
      ),
    );
  }
}

class FicheMembre extends StatefulWidget {
  const FicheMembre({super.key, required this.c, this.membre});

  final Collecte c;
  final Map<String, Object?>? membre;

  @override
  State<FicheMembre> createState() => _FicheMembreState();
}

class _FicheMembreState extends State<FicheMembre> {
  final cle = GlobalKey<FormState>();
  late final nom = TextEditingController(
    text: widget.membre?['nom'] as String? ?? '',
  );
  late final prenom = TextEditingController(
    text: widget.membre?['prenom'] as String? ?? '',
  );
  late final age = TextEditingController(
    text: (widget.membre?['age'] as int? ?? 0) > 0
        ? '${widget.membre!['age']}'
        : '',
  );
  final telephone = TextEditingController();
  final npi = TextEditingController();
  late final quartier = TextEditingController(
    text: widget.membre?['quartier'] as String? ?? '',
  );
  late final profession = TextEditingController(
    text: widget.membre?['profession'] as String? ?? '',
  );

  bool get inscription => widget.membre == null;

  @override
  void dispose() {
    for (final x in [nom, prenom, age, telephone, npi, quartier, profession]) {
      x.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final numeroActuel = widget.membre?['telephone'] as String?;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: cle,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Avatar(
                    inscription ? '+' : nomComplet(widget.membre!),
                    rayon: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      inscription
                          ? 'Nouveau participant'
                          : nomComplet(widget.membre!),
                      style: texte.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextFormField(
                key: const Key('champ-prenom'),
                controller: prenom,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Prénom',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-nom'),
                controller: nom,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nom',
                  prefixIcon: Icon(Icons.badge_rounded),
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Le nom est obligatoire' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-age'),
                controller: age,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(3),
                ],
                decoration: const InputDecoration(
                  labelText: 'Âge',
                  prefixIcon: Icon(Icons.cake_outlined),
                ),
                validator: (v) {
                  if ((v ?? '').isEmpty) return null;
                  final n = int.parse(v!);
                  return n < 1 || n > 120 ? 'Âge entre 1 et 120 ans' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-telephone'),
                controller: telephone,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                ],
                decoration: InputDecoration(
                  labelText: inscription ? 'Téléphone' : 'Nouveau numéro',
                  helperText: inscription
                      ? null
                      : 'Actuel : ${numeroActuel ?? 'inconnu'}. Laisser vide pour le garder.',
                  prefixIcon: const Icon(Icons.phone_rounded),
                ),
                validator: (v) {
                  final chiffres = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                  if (chiffres.isEmpty) {
                    return inscription ? 'Le téléphone est obligatoire' : null;
                  }
                  return chiffres.length < 8 ? 'Numéro trop court' : null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-npi'),
                controller: npi,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  labelText: 'Nouveau NPI',
                  helperText:
                      'Actuel : ${(widget.membre?['npi'] as String?)?.isNotEmpty == true ? widget.membre!['npi'] : 'non renseigné'}. '
                      'Laisser vide pour le garder.',
                  prefixIcon: const Icon(Icons.credit_card_rounded),
                ),
                validator: (v) =>
                    (v ?? '').isEmpty || RegExp(r'^[0-9]{10}$').hasMatch(v!)
                    ? null
                    : 'Le NPI a 10 chiffres',
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-quartier'),
                controller: quartier,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Quartier de résidence',
                  prefixIcon: Icon(Icons.home_work_outlined),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('champ-profession'),
                controller: profession,
                decoration: const InputDecoration(
                  labelText: 'Profession',
                  prefixIcon: Icon(Icons.work_outline_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: context.attenue,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Le numéro et le NPI complets ne sont jamais affichés (protection des données).',
                      style: texte.bodySmall?.copyWith(color: context.attenue),
                    ),
                  ),
                ],
              ),
              if (!inscription && widget.membre!['en_conflit'] == true) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.alerte.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: context.alerte),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Fiche modifiée ailleurs en même temps. L\'organisatrice choisira la bonne version.',
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => FeuilleSignalement(
                              widget.c,
                              membre: widget.membre!['membre'] as String,
                            ),
                          );
                        },
                        child: const Text('Signaler'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('enregistrer-fiche'),
                onPressed: _enregistrer,
                icon: const Icon(Icons.save_rounded),
                label: Text(inscription ? 'Inscrire' : 'Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _enregistrer() async {
    if (!cle.currentState!.validate()) return;
    final numero = telephone.text.replaceAll(' ', '').trim();
    await widget.c.enregistrerFiche(
      membre: widget.membre?['membre'] as String?,
      nom: nom.text.trim(),
      prenom: prenom.text.trim(),
      age: int.tryParse(age.text) ?? 0,
      telephone: numero.isEmpty ? null : numero,
      npi: npi.text.trim().isEmpty ? null : npi.text.trim(),
      quartier: quartier.text.trim(),
      profession: profession.text.trim(),
    );
    if (mounted) Navigator.pop(context, true);
  }
}
