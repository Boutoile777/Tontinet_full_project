/// Inscription d'un nouveau membre, en trois étapes :
///   1. son identité (nom, prénom, âge, téléphone, NPI, quartier, profession) ;
///   2. la lecture du règlement intérieur de la tontine ;
///   3. sa signature sur une feuille blanche.
///
/// Tout est gardé sur le téléphone puis envoyé (fiche, puis règlement signé) :
/// l'inscription fonctionne sans réseau.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../reglement.dart';
import '../theme.dart';
import 'communs.dart';
import 'signature.dart';

class EcranInscription extends StatefulWidget {
  const EcranInscription(this.c, {super.key});

  final Collecte c;

  @override
  State<EcranInscription> createState() => _EcranInscriptionState();
}

class _EcranInscriptionState extends State<EcranInscription> {
  int etape = 0;
  final cle = GlobalKey<FormState>();
  final prenom = TextEditingController();
  final nom = TextEditingController();
  final age = TextEditingController();
  final telephone = TextEditingController();
  final npi = TextEditingController();
  final quartier = TextEditingController();
  final profession = TextEditingController();
  final signature = ControleurSignature();
  final defilement = ScrollController();
  bool reglementLuJusquauBout = false;
  bool accepte = false;
  bool enCours = false;
  late final Reglement reglement = reglementDe(widget.c.tontine!);

  @override
  void initState() {
    super.initState();
    defilement.addListener(() {
      if (!reglementLuJusquauBout &&
          defilement.position.pixels >=
              defilement.position.maxScrollExtent - 24) {
        setState(() => reglementLuJusquauBout = true);
      }
    });
    signature.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final x in [prenom, nom, age, telephone, npi, quartier, profession]) {
      x.dispose();
    }
    signature.dispose();
    defilement.dispose();
    super.dispose();
  }

  String get nomComplet => '${prenom.text.trim()} ${nom.text.trim()}'.trim();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nouvelle inscription'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: _Etapes(etape),
        ),
      ),
      body: SafeArea(
        child: switch (etape) {
          0 => _identite(context),
          1 => _reglement(context),
          _ => _signature(context),
        },
      ),
    );
  }

  // ------------------------------------------------------------ 1. identité
  Widget _identite(BuildContext context) {
    String? obligatoire(String? v) =>
        (v ?? '').trim().isEmpty ? 'Obligatoire' : null;
    return Form(
      key: cle,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Remplissage(widget.c),
          const SizedBox(height: 20),
          Text(
            'Qui est le nouveau membre ?',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          _champ(
            prenom,
            'Prénom',
            Icons.badge_outlined,
            cle: 'ins-prenom',
            valider: obligatoire,
            mots: true,
          ),
          _champ(
            nom,
            'Nom',
            Icons.badge_rounded,
            cle: 'ins-nom',
            valider: obligatoire,
            mots: true,
          ),
          _champ(
            age,
            'Âge',
            Icons.cake_outlined,
            cle: 'ins-age',
            clavier: TextInputType.number,
            filtres: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            valider: (v) {
              final n = int.tryParse(v ?? '');
              if (n == null) return 'Obligatoire';
              return n < 18 || n > 120
                  ? 'Le membre doit être majeur (18 ans ou plus)'
                  : null;
            },
          ),
          _champ(
            telephone,
            'Téléphone',
            Icons.phone_rounded,
            cle: 'ins-telephone',
            clavier: TextInputType.phone,
            filtres: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]'))],
            valider: (v) =>
                (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length < 8
                ? 'Numéro trop court'
                : null,
          ),
          _champ(
            npi,
            'NPI (10 chiffres)',
            Icons.credit_card_rounded,
            cle: 'ins-npi',
            aide: 'Numéro Personnel d\'Identification, sur la carte d\'identité ou le certificat ANIP',
            clavier: TextInputType.number,
            filtres: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            valider: (v) => RegExp(r'^[0-9]{10}$').hasMatch(v ?? '')
                ? null
                : 'Le NPI a 10 chiffres',
          ),
          _champ(
            quartier,
            'Quartier de résidence',
            Icons.home_work_outlined,
            cle: 'ins-quartier',
            valider: obligatoire,
            mots: true,
          ),
          _champ(
            profession,
            'Profession',
            Icons.work_outline_rounded,
            cle: 'ins-profession',
            valider: obligatoire,
          ),
          const Encart(
            icone: Icons.lock_outline_rounded,
            texte:
                'Le téléphone et le NPI ne seront jamais affichés en entier.',
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('ins-suivant-1'),
            onPressed: () {
              if (cle.currentState!.validate()) setState(() => etape = 1);
            },
            child: const Text('Suivant : le règlement'),
          ),
        ],
      ),
    );
  }

  Widget _champ(
    TextEditingController ctl,
    String libelle,
    IconData icone, {
    required String cle,
    String? aide,
    TextInputType? clavier,
    List<TextInputFormatter>? filtres,
    String? Function(String?)? valider,
    bool mots = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: Key(cle),
        controller: ctl,
        keyboardType: clavier,
        inputFormatters: filtres,
        textCapitalization: mots
            ? TextCapitalization.words
            : TextCapitalization.sentences,
        validator: valider,
        decoration: InputDecoration(
          labelText: libelle,
          helperText: aide,
          helperMaxLines: 2,
          prefixIcon: Icon(icone),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 2. règlement
  Widget _reglement(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return Column(
      children: [
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            decoration: BoxDecoration(
              color: Colors.white, // une page de papier, même en thème sombre
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Couleurs.trait),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Couleurs.encre, height: 1.45),
              child: ListView(
                key: const Key('texte-reglement'),
                controller: defilement,
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'Règlement intérieur',
                    textAlign: TextAlign.center,
                    style: texte.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: Couleurs.encre,
                    ),
                  ),
                  Text(
                    '« ${reglement.nomTontine} » · version ${reglement.version}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Couleurs.gris),
                  ),
                  const SizedBox(height: 16),
                  for (final a in reglement.articles) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: Text(
                        a.titre,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: Couleurs.primaire,
                        ),
                      ),
                    ),
                    for (final p in a.points)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '•  ',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            Expanded(
                              child: Text(
                                p,
                                style: const TextStyle(fontSize: 15),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  const Text(
                    '— Fin du règlement —',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Couleurs.gris),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            children: [
              if (!reglementLuJusquauBout)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.swipe_down_rounded,
                        color: context.attenue,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Faites défiler jusqu\'à la fin du règlement',
                          style: TextStyle(color: context.attenue),
                        ),
                      ),
                    ],
                  ),
                ),
              CheckboxListTile(
                key: const Key('accepter-reglement'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: accepte,
                onChanged: reglementLuJusquauBout
                    ? (v) => setState(() => accepte = v ?? false)
                    : null,
                title: Text(
                  '$nomComplet a lu (ou s\'est fait lire) le règlement et l\'accepte.',
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => setState(() => etape = 0),
                      child: const Text('Retour'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const Key('ins-suivant-2'),
                      onPressed: accepte
                          ? () => setState(() => etape = 2)
                          : null,
                      child: const Text('Suivant : signer'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ 3. signature
  Widget _signature(BuildContext context) {
    final d = DateTime.now();
    final date =
        '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Signature de $nomComplet',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(
            '« Lu et approuvé » — règlement de ${reglement.nomTontine}, version ${reglement.version}.',
            style: TextStyle(color: context.attenue),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FeuilleSignature(
              controleur: signature,
              mention: '$nomComplet · ${quartier.text.trim()}, le $date',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('effacer-signature'),
              onPressed: signature.vide ? null : signature.effacer,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Recommencer'),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => etape = 1),
                  child: const Text('Retour'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  key: const Key('valider-inscription'),
                  onPressed: signature.suffisante && !enCours ? _valider : null,
                  icon: const Icon(Icons.how_to_reg_rounded),
                  label: const Text('Valider l\'inscription'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _valider() async {
    setState(() => enCours = true);
    final png = await signature.versPngBase64();
    await widget.c.inscrire(
      nom: nom.text.trim(),
      prenom: prenom.text.trim(),
      age: int.parse(age.text),
      telephone: telephone.text.replaceAll(' ', '').trim(),
      npi: npi.text.trim(),
      quartier: quartier.text.trim(),
      profession: profession.text.trim(),
      reglement: reglement,
      signaturePng: png,
    );
    if (mounted) Navigator.pop(context, true);
  }
}

/// Remplissage de la tontine (maquette) : nom, inscrits sur places, barre.
class _Remplissage extends StatelessWidget {
  const _Remplissage(this.c);
  final Collecte c;

  @override
  Widget build(BuildContext context) {
    final inscrits = c.nbMembres - c.placesRestantes;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.nomTontine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '$inscrits / ${c.nbMembres} inscrits',
                  style: TextStyle(color: context.attenue, fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 10),
            BarreProgression(
              part: c.nbMembres == 0 ? 0 : inscrits / c.nbMembres,
            ),
          ],
        ),
      ),
    );
  }
}

/// Bandeau des trois étapes.
class _Etapes extends StatelessWidget {
  const _Etapes(this.courante);
  final int courante;

  @override
  Widget build(BuildContext context) {
    const noms = ['Identité', 'Règlement', 'Signature'];
    final primaire = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(
        children: [
          for (var i = 0; i < noms.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Divider(
                  color: i <= courante ? primaire : context.bordure,
                  thickness: 1,
                ),
              ),
            CircleAvatar(
              radius: 14,
              backgroundColor: i <= courante ? primaire : context.bordure,
              child: i < courante
                  ? const Icon(
                      Icons.check_rounded,
                      size: 16,
                      color: Colors.white,
                    )
                  : Text(
                      '${i + 1}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
            const SizedBox(width: 6),
            // sur un petit écran, seul le nom de l'étape en cours s'affiche en entier
            Flexible(
              flex: i == courante ? 4 : 2,
              child: Text(
                noms[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: i == courante ? FontWeight.w800 : FontWeight.w500,
                  color: i <= courante ? null : context.attenue,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
