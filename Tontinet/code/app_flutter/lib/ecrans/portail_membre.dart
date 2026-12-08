/// Écrans du portail membre : choix de l'espace, connexion / activation,
/// mes tontines, mes notifications. Le membre ne saisit rien (lecture seule).
library;

import 'package:material_ui/material_ui.dart';

import '../membre.dart';
import '../theme.dart';
import 'communs.dart';
import 'connexion.dart';

// ------------------------------------------------------------ choix de l'espace
class EcranChoixEspace extends StatelessWidget {
  const EcranChoixEspace({super.key, required this.surChoix});
  final void Function(String portail) surChoix;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return PageFormulaire(
      enfants: [
        const Align(alignment: Alignment.centerLeft, child: Logo()),
        const SizedBox(height: 36),
        Text(
          'Bienvenue',
          style: texte.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Choisissez votre espace.',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 20),
        _CarteEspace(
          cle: 'espace-membre',
          icone: Icons.account_balance_wallet_outlined,
          titre: 'Je suis membre',
          detail: 'Suivre mes cotisations, savoir qui reçoit la cagnotte.',
          surToucher: () => surChoix('membre'),
        ),
        const SizedBox(height: 12),
        _CarteEspace(
          cle: 'espace-collecteur',
          icone: Icons.map_outlined,
          titre: 'Je suis collecteur',
          detail: 'Inscrire les participants, encaisser les cotisations.',
          surToucher: () => surChoix('collecteur'),
        ),
      ],
    );
  }
}

class _CarteEspace extends StatelessWidget {
  const _CarteEspace({
    required this.cle,
    required this.icone,
    required this.titre,
    required this.detail,
    required this.surToucher,
  });
  final String cle;
  final IconData icone;
  final String titre;
  final String detail;
  final VoidCallback surToucher;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: Key(cle),
      onTap: surToucher,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Pastille(icone, context.primaire, taille: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titre,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(detail, style: TextStyle(color: context.attenue)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.attenue),
          ],
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------ connexion / activation
class EcranConnexionMembre extends StatefulWidget {
  const EcranConnexionMembre(this.m, {super.key, required this.changerEspace});
  final EspaceMembre m;
  final VoidCallback changerEspace;

  @override
  State<EcranConnexionMembre> createState() => _EcranConnexionMembreState();
}

class _EcranConnexionMembreState extends State<EcranConnexionMembre> {
  /// Première connexion (téléphone + NPI) ou connexion habituelle.
  bool premiere = false;
  final telephone = TextEditingController();
  final npi = TextEditingController();
  final motDePasse = TextEditingController();
  final confirmation = TextEditingController();
  String? erreur;
  bool enCours = false;

  @override
  void initState() {
    super.initState();
    for (final c in [telephone, npi, motDePasse, confirmation]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [telephone, npi, motDePasse, confirmation]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _telephoneValide =>
      telephone.text.replaceAll(RegExp(r'[^0-9]'), '').length >= 8;

  bool get remplie => premiere
      ? _telephoneValide &&
            RegExp(r'^[0-9]{10}$').hasMatch(npi.text.trim()) &&
            motDePasse.text.length >= 8 &&
            confirmation.text == motDePasse.text
      : _telephoneValide && motDePasse.text.isNotEmpty;

  Future<void> _valider() async {
    if (!remplie || enCours) return;
    setState(() {
      enCours = true;
      erreur = null;
    });
    final e = premiere
        ? await widget.m.activer(
            telephone.text,
            npi.text.trim(),
            motDePasse.text,
          )
        : await widget.m.seConnecter(telephone.text, motDePasse.text);
    if (mounted) {
      setState(() {
        enCours = false;
        erreur = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return PageFormulaire(
      enfants: [
        const Align(alignment: Alignment.centerLeft, child: Logo()),
        const SizedBox(height: 36),
        Text(
          premiere ? 'Première connexion' : 'Connexion',
          style: texte.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Espace membre',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 24),
        SegmentedButton<bool>(
          key: const Key('mode-membre'),
          segments: const [
            ButtonSegment(value: false, label: Text('J\'ai un compte')),
            ButtonSegment(value: true, label: Text('Première fois')),
          ],
          selected: {premiere},
          onSelectionChanged: (v) => setState(() {
            premiere = v.first;
            erreur = null;
          }),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('membre-telephone'),
          controller: telephone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Numéro de téléphone',
            hintText: 'celui donné au collecteur',
            suffixIcon: Icon(Icons.phone_outlined),
          ),
        ),
        if (premiere) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('membre-npi'),
            controller: npi,
            keyboardType: TextInputType.number,
            maxLength: 10,
            decoration: const InputDecoration(
              labelText: 'NPI (10 chiffres)',
              suffixIcon: Icon(Icons.fingerprint_rounded),
              counterText: '',
            ),
          ),
        ],
        const SizedBox(height: 12),
        ChampMotDePasse(
          key: const Key('membre-mot-de-passe'),
          controleur: motDePasse,
          libelle: premiere ? 'Choisissez un mot de passe' : 'Mot de passe',
          aide: premiere ? '8 caractères au moins' : null,
          surValider: premiere ? null : _valider,
        ),
        if (premiere) ...[
          const SizedBox(height: 12),
          ChampMotDePasse(
            key: const Key('membre-confirmation'),
            controleur: confirmation,
            libelle: 'Confirmez le mot de passe',
            surValider: _valider,
          ),
        ],
        MessageErreur(erreur),
        FilledButton(
          key: const Key('membre-valider'),
          onPressed: remplie && !enCours ? _valider : null,
          child: enCours
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : Text(premiere ? 'Activer mon compte' : 'Se connecter'),
        ),
        const SizedBox(height: 16),
        Text(
          premiere
              ? 'Votre téléphone et votre NPI sont ceux que vous avez donnés au collecteur à l\'inscription.'
              : 'Mot de passe oublié ? Demandez à votre collecteur de prévenir l\'organisatrice.',
          textAlign: TextAlign.center,
          style: texte.bodySmall?.copyWith(color: context.attenue),
        ),
        TextButton(
          key: const Key('changer-espace'),
          onPressed: widget.changerEspace,
          child: const Text('Je suis collecteur'),
        ),
      ],
    );
  }
}
