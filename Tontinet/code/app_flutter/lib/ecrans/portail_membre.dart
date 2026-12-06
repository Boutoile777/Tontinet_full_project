/// Écrans du portail membre : choix de l'espace, connexion / activation,
/// mes tontines, mes notifications. Le membre ne saisit rien (lecture seule).
library;

import 'package:material_ui/material_ui.dart';

import '../membre.dart';
import '../theme.dart';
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
        const Center(child: _Embleme()),
        const SizedBox(height: 18),
        const Center(child: Marque(taille: 44)),
        const SizedBox(height: 36),
        Text(
          'Bienvenue',
          style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Choisissez votre espace.',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 20),
        _CarteEspace(
          cle: 'espace-membre',
          icone: Icons.person_rounded,
          titre: 'Je suis membre',
          detail: 'Suivre mes cotisations, savoir qui reçoit la cagnotte.',
          surToucher: () => surChoix('membre'),
        ),
        const SizedBox(height: 12),
        _CarteEspace(
          cle: 'espace-collecteur',
          icone: Icons.badge_rounded,
          titre: 'Je suis collecteur',
          detail: 'Inscrire les participants, encaisser les cotisations.',
          surToucher: () => surChoix('collecteur'),
        ),
      ],
    );
  }
}

/// Emblème de l'accueil : une tirelire, la cagnotte commune de la tontine.
class _Embleme extends StatelessWidget {
  const _Embleme();

  @override
  Widget build(BuildContext context) {
    final p = context.primaire;
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p, Color.lerp(p, Colors.black, 0.35)!],
        ),
        boxShadow: [
          BoxShadow(
            color: p.withValues(alpha: 0.30),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Icon(
        Icons.savings_rounded,
        size: 48,
        color: Colors.white,
        semanticLabel: 'TontiNet',
      ),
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
    child: ListTile(
      key: Key(cle),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: context.primaire.withValues(alpha: 0.12),
        child: Icon(icone, color: context.primaire),
      ),
      title: Text(titre, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(detail),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: surToucher,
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
        const Center(child: Marque(taille: 44)),
        const SizedBox(height: 6),
        Text(
          'Espace membre',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 28),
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
