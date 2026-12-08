/// Éléments partagés par les écrans : bandeau réseau, carte verte,
/// barre de progression, étiquettes d'état.
library;

import 'package:material_ui/material_ui.dart';

import '../collecte.dart';
import '../theme.dart';

/// Bandeau en haut de l'écran : le collecteur voit toujours si ses saisies
/// sont arrivées au serveur. Couleur ET icône ET texte (lisible en plein soleil
/// et par les daltoniens).
class BandeauReseau extends StatelessWidget {
  const BandeauReseau(this.c, {super.key, this.onEnvoyer});

  final Collecte c;
  final VoidCallback? onEnvoyer;

  @override
  Widget build(BuildContext context) {
    final (couleur, icone, texte) = switch (c.etatReseau) {
      EtatReseau.aJour => (
        context.succes,
        Icons.cloud_done_rounded,
        'Tout est envoyé',
      ),
      EtatReseau.envoi => (
        context.attente,
        Icons.cloud_upload_rounded,
        '${c.enAttente} en attente · envoi…',
      ),
      EtatReseau.horsLigne => (
        context.alerte,
        Icons.cloud_off_rounded,
        'Hors ligne · ${c.enAttente} en attente · essai dans ${c.secondesAvantEssai} s',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        key: Key('bandeau'),
        duration: Duration(milliseconds: 300),
        margin: EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: couleur.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: couleur.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(icone, color: couleur),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                texte,
                style: TextStyle(
                  color: couleur,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            if (c.etatReseau == EtatReseau.horsLigne && onEnvoyer != null)
              TextButton(onPressed: onEnvoyer, child: Text('Réessayer')),
          ],
        ),
      ),
    );
  }
}

/// Carte mise en avant (maquette) : fond vert foncé, texte blanc, un cercle
/// décoratif en haut à droite. Sert au tour en cours (membre et collecteur).
class CarteVerte extends StatelessWidget {
  const CarteVerte({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// Texte secondaire sur la carte.
  static final doux = Colors.white.withValues(alpha: 0.78);

  @override
  Widget build(BuildContext context) {
    final sombre = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        color: sombre ? const Color(0xFF0B3D2E) : Couleurs.primaireFonce,
        child: Stack(
          children: [
            Positioned(
              top: -40,
              right: -30,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
            ),
            Padding(
              padding: padding ?? const EdgeInsets.all(20),
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: Colors.white),
                child: IconTheme.merge(
                  data: const IconThemeData(color: Colors.white),
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barre de progression arrondie (maquette), animée.
class BarreProgression extends StatelessWidget {
  const BarreProgression({
    super.key,
    required this.part,
    this.couleur,
    this.fond,
    this.hauteur = 8,
  });

  final double part;
  final Color? couleur;
  final Color? fond;
  final double hauteur;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: part.clamp(0, 1)),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        value: v,
        minHeight: hauteur,
        color: couleur ?? (v >= 1 ? context.succes : context.primaire),
        backgroundColor: fond ?? context.bordure,
      ),
    ),
  );
}

/// Étiquette de statut (maquette) : texte coloré sur fond doux, sans icône.
class Etiquette extends StatelessWidget {
  const Etiquette(this.texte, {super.key, required this.couleur, this.fond});

  final String texte;
  final Color couleur;

  /// Fond ; par défaut la couleur, très atténuée.
  final Color? fond;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: fond ?? couleur.withValues(alpha: 0.12),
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

/// Pastille d'état d'une cotisation (icône + texte).
class PastilleEtat extends StatelessWidget {
  const PastilleEtat({
    super.key,
    required this.icone,
    required this.texte,
    required this.couleur,
  });

  final IconData icone;
  final String texte;
  final Color couleur;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: couleur.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 16, color: couleur),
        const SizedBox(width: 4),
        Text(
          texte,
          style: TextStyle(
            color: couleur,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );
}

/// Icône posée sur un rond de sa couleur, très atténuée (maquette).
class Pastille extends StatelessWidget {
  const Pastille(this.icone, this.couleur, {super.key, this.taille = 40});

  final IconData icone;
  final Color couleur;
  final double taille;

  @override
  Widget build(BuildContext context) => Container(
    width: taille,
    height: taille,
    decoration: BoxDecoration(
      color: couleur.withValues(alpha: 0.14),
      shape: BoxShape.circle,
    ),
    child: Icon(icone, color: couleur, size: taille * 0.5),
  );
}

/// Encart d'information (maquette) : icône et texte sur fond doux.
class Encart extends StatelessWidget {
  const Encart({
    super.key,
    required this.icone,
    required this.texte,
    this.couleur,
  });

  final IconData icone;
  final String texte;

  /// Couleur de l'icône et du fond ; « info » par défaut.
  final Color? couleur;

  @override
  Widget build(BuildContext context) {
    final c = couleur ?? context.info;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icone, size: 20, color: c),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texte,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
