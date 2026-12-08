/// Connexion du collecteur (TP7) : email et mot de passe remis par
/// l'organisatrice, « mot de passe oublié », changement du mot de passe
/// provisoire.
library;

import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../theme.dart';

/// L'adresse e-mail du collecteur est son identifiant.
bool emailValide(String e) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e.trim());

/// Le nom de l'application, en deux couleurs : « Tonti » + « Net ».
class Marque extends StatelessWidget {
  const Marque({super.key, this.taille = 22});
  final double taille;

  @override
  Widget build(BuildContext context) {
    final encre = Theme.of(context).colorScheme.onSurface;
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: taille,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          height: 1.1,
        ),
        children: [
          TextSpan(
            text: 'Tonti',
            style: TextStyle(color: encre),
          ),
          TextSpan(
            text: 'Net',
            style: TextStyle(color: context.primaire),
          ),
        ],
      ),
      semanticsLabel: 'TontiNet',
    );
  }
}

/// Logo (maquette) : carré vert marqué « T », suivi du nom de l'application.
class Logo extends StatelessWidget {
  const Logo({super.key, this.taille = 40});
  final double taille;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: taille,
        height: taille,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Couleurs.primaire,
          borderRadius: BorderRadius.circular(taille * 0.28),
        ),
        child: Text(
          'T',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: taille * 0.55,
            height: 1,
          ),
        ),
      ),
      SizedBox(width: taille * 0.25),
      Marque(taille: taille * 0.6),
    ],
  );
}

/// Mise en page commune des écrans de connexion.
class PageFormulaire extends StatelessWidget {
  const PageFormulaire({super.key, required this.enfants, this.retour = false});
  final List<Widget> enfants;
  final bool retour;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: retour ? AppBar() : null,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: enfants,
            ),
          ),
        ),
      ),
    ),
  );
}

class MessageErreur extends StatelessWidget {
  const MessageErreur(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox(height: 8)
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Container(
            key: const Key('erreur-connexion'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: context.alerte.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(message!, style: TextStyle(color: context.alerte)),
          ),
        );
}

/// Champ mot de passe avec bouton « afficher ».
class ChampMotDePasse extends StatefulWidget {
  const ChampMotDePasse({
    super.key,
    required this.controleur,
    required this.libelle,
    this.aide,
    this.surValider,
  });
  final TextEditingController controleur;
  final String libelle;
  final String? aide;
  final VoidCallback? surValider;

  @override
  State<ChampMotDePasse> createState() => _ChampMotDePasseState();
}

class _ChampMotDePasseState extends State<ChampMotDePasse> {
  bool cache = true;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controleur,
    obscureText: cache,
    autocorrect: false,
    enableSuggestions: false,
    onSubmitted: (_) => widget.surValider?.call(),
    decoration: InputDecoration(
      labelText: widget.libelle,
      helperText: widget.aide,
      suffixIcon: IconButton(
        tooltip: cache ? 'Afficher' : 'Masquer',
        icon: Icon(
          cache ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => cache = !cache),
      ),
    ),
  );
}

// ------------------------------------------------------------ connexion
class EcranConnexion extends StatefulWidget {
  const EcranConnexion(this.c, {super.key});
  final Collecte c;

  @override
  State<EcranConnexion> createState() => _EcranConnexionState();
}

class _EcranConnexionState extends State<EcranConnexion> {
  late final email = TextEditingController(text: widget.c.collecteur);
  final motDePasse = TextEditingController();
  String? erreur;
  bool enCours = false;

  @override
  void initState() {
    super.initState();
    motDePasse.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    email.dispose();
    motDePasse.dispose();
    super.dispose();
  }

  bool get remplie => emailValide(email.text) && motDePasse.text.isNotEmpty;

  Future<void> _valider() async {
    if (!remplie || enCours) return;
    setState(() {
      enCours = true;
      erreur = null;
    });
    final e = await widget.c.seConnecter(email.text, motDePasse.text);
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
          'Connexion',
          style: texte.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Espace collecteur',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 24),
        TextField(
          key: const Key('email'),
          controller: email,
          autocorrect: false,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Adresse e-mail',
            hintText: 'nom@exemple.com',
            suffixIcon: Icon(Icons.mail_outline_rounded),
          ),
        ),
        const SizedBox(height: 12),
        ChampMotDePasse(
          key: const Key('mot-de-passe'),
          controleur: motDePasse,
          libelle: 'Mot de passe',
          surValider: _valider,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const Key('mot-de-passe-oublie'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) =>
                    EcranMotDePasseOublie(widget.c, email: email.text),
              ),
            ),
            child: const Text('Mot de passe oublié ?'),
          ),
        ),
        MessageErreur(erreur),
        FilledButton(
          key: const Key('se-connecter'),
          onPressed: remplie && !enCours ? _valider : null,
          child: enCours
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Text('Se connecter'),
        ),
        const SizedBox(height: 24),
        Text(
          'Votre compte est créé par l\'organisatrice avec votre adresse e-mail ; elle vous remet votre premier mot de passe.',
          textAlign: TextAlign.center,
          style: texte.bodySmall?.copyWith(color: context.attenue),
        ),
        if (widget.c.changerEspace != null)
          TextButton(
            key: const Key('changer-espace'),
            onPressed: widget.c.changerEspace,
            child: const Text('Je suis membre'),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------ mot de passe oublié
class EcranMotDePasseOublie extends StatefulWidget {
  const EcranMotDePasseOublie(this.c, {super.key, this.email = ''});
  final Collecte c;
  final String email;

  @override
  State<EcranMotDePasseOublie> createState() => _EcranMotDePasseOublieState();
}

class _EcranMotDePasseOublieState extends State<EcranMotDePasseOublie> {
  late final email = TextEditingController(text: widget.email.trim());
  String? erreur;
  bool envoye = false;
  bool enCours = false;

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    if (envoye) {
      return PageFormulaire(
        retour: true,
        enfants: [
          Icon(Icons.mark_email_read_outlined, size: 56, color: context.succes),
          const SizedBox(height: 16),
          Text(
            'Demande envoyée',
            key: const Key('demande-envoyee'),
            textAlign: TextAlign.center,
            style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'L\'organisatrice va vous remettre un mot de passe provisoire. '
            'À votre prochaine connexion, vous en choisirez un nouveau.',
            textAlign: TextAlign.center,
            style: TextStyle(color: context.attenue),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Retour à la connexion'),
          ),
        ],
      );
    }
    return PageFormulaire(
      retour: true,
      enfants: [
        Text(
          'Mot de passe oublié',
          style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Text(
          'Saisissez l\'adresse e-mail de votre compte : l\'organisatrice sera prévenue et vous remettra un mot de passe provisoire.',
          style: TextStyle(color: context.attenue),
        ),
        const SizedBox(height: 20),
        TextField(
          key: const Key('email-oubli'),
          controller: email,
          autocorrect: false,
          keyboardType: TextInputType.emailAddress,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Adresse e-mail',
            suffixIcon: Icon(Icons.mail_outline_rounded),
          ),
        ),
        MessageErreur(erreur),
        FilledButton(
          key: const Key('envoyer-demande'),
          onPressed: !emailValide(email.text) || enCours
              ? null
              : () async {
                  setState(() => enCours = true);
                  final e = await widget.c.demanderNouveauMotDePasse(
                    email.text,
                  );
                  if (!mounted) return;
                  setState(() {
                    enCours = false;
                    erreur = e;
                    envoye = e == null;
                  });
                },
          child: const Text('Prévenir l\'organisatrice'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------ changer le mot de passe
/// Obligatoire après un mot de passe provisoire ; possible aussi depuis « Mon compte ».
class EcranNouveauMotDePasse extends StatefulWidget {
  const EcranNouveauMotDePasse(this.c, {super.key, this.obligatoire = true});
  final Collecte c;
  final bool obligatoire;

  @override
  State<EcranNouveauMotDePasse> createState() => _EcranNouveauMotDePasseState();
}

class _EcranNouveauMotDePasseState extends State<EcranNouveauMotDePasse> {
  final ancien = TextEditingController();
  final nouveau = TextEditingController();
  final confirmation = TextEditingController();
  String? erreur;
  bool enCours = false;

  @override
  void initState() {
    super.initState();
    for (final x in [ancien, nouveau, confirmation]) {
      x.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final x in [ancien, nouveau, confirmation]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _valider() async {
    if (nouveau.text.length < 8) {
      setState(() => erreur = 'Au moins 8 caractères.');
      return;
    }
    if (nouveau.text != confirmation.text) {
      setState(() => erreur = 'Les deux mots de passe ne sont pas identiques.');
      return;
    }
    setState(() {
      enCours = true;
      erreur = null;
    });
    final e = await widget.c.changerMotDePasse(ancien.text, nouveau.text);
    if (!mounted) return;
    setState(() {
      enCours = false;
      erreur = e;
    });
    if (e == null && !widget.obligatoire) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Mot de passe changé.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return PageFormulaire(
      retour: !widget.obligatoire,
      enfants: [
        if (widget.obligatoire) ...[
          const Align(alignment: Alignment.centerLeft, child: Logo()),
          const SizedBox(height: 32),
        ],
        Text(
          widget.obligatoire
              ? 'Choisissez votre mot de passe'
              : 'Changer mon mot de passe',
          style: texte.titleLarge?.copyWith(fontWeight: FontWeight.w800),
        ),
        if (widget.obligatoire)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Le mot de passe remis par l\'organisatrice est provisoire. Remplacez-le par un mot de passe connu de vous seul.',
              style: TextStyle(color: context.attenue),
            ),
          ),
        const SizedBox(height: 20),
        ChampMotDePasse(
          key: const Key('ancien-mot-de-passe'),
          controleur: ancien,
          libelle: widget.obligatoire
              ? 'Mot de passe provisoire'
              : 'Mot de passe actuel',
        ),
        const SizedBox(height: 12),
        ChampMotDePasse(
          key: const Key('nouveau-mot-de-passe'),
          controleur: nouveau,
          libelle: 'Nouveau mot de passe',
          aide: '8 caractères au moins',
        ),
        const SizedBox(height: 12),
        ChampMotDePasse(
          key: const Key('confirmation-mot-de-passe'),
          controleur: confirmation,
          libelle: 'Confirmer le nouveau mot de passe',
          surValider: _valider,
        ),
        MessageErreur(erreur),
        FilledButton(
          key: const Key('valider-mot-de-passe'),
          onPressed:
              ancien.text.isEmpty ||
                  nouveau.text.isEmpty ||
                  confirmation.text.isEmpty ||
                  enCours
              ? null
              : _valider,
          child: const Text('Valider'),
        ),
        if (widget.obligatoire)
          TextButton(
            onPressed: widget.c.seDeconnecter,
            child: const Text('Annuler et se déconnecter'),
          ),
      ],
    );
  }
}
