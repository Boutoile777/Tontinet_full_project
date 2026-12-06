/// Éléments partagés par les écrans : bandeau réseau, anneau du tour.
library;

import 'dart:math' as math;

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

/// Anneau de progression du tour : part collectée sur le montant attendu.
class AnneauTour extends StatelessWidget {
  const AnneauTour({
    super.key,
    required this.part,
    required this.centre,
    this.taille = 112,
  });

  final double part;
  final Widget centre;
  final double taille;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: part.clamp(0, 1)),
      duration: Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox.square(
        dimension: taille,
        child: CustomPaint(
          painter: _PeintreAnneau(
            v,
            context.bordure,
            v >= 1 ? context.succes : context.primaire,
          ),
          child: Center(child: centre),
        ),
      ),
    );
  }
}

class _PeintreAnneau extends CustomPainter {
  _PeintreAnneau(this.part, this.fond, this.couleur);
  final double part;
  final Color fond;
  final Color couleur;

  @override
  void paint(Canvas canvas, Size size) {
    const epaisseur = 7.0;
    final rect = Offset.zero & size;
    final zone = rect.deflate(epaisseur / 2);
    final pinceauFond = Paint()
      ..color = fond
      ..style = PaintingStyle.stroke
      ..strokeWidth = epaisseur;
    canvas.drawArc(zone, 0, 2 * math.pi, false, pinceauFond);
    if (part <= 0) return;
    final trait = Paint()
      ..color = couleur
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = epaisseur;
    canvas.drawArc(zone, -math.pi / 2, 2 * math.pi * part, false, trait);
  }

  @override
  bool shouldRepaint(_PeintreAnneau ancien) =>
      ancien.part != part || ancien.fond != fond || ancien.couleur != couleur;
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
