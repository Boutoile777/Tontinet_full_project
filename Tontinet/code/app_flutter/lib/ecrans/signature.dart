/// « Papier blanc » où le membre signe avec le doigt.
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Garde les traits de la signature et sait les exporter en PNG.
class ControleurSignature extends ChangeNotifier {
  final List<List<Offset>> traits = [];
  Size taille = Size.zero;

  bool get vide => traits.isEmpty;

  /// Une signature trop courte (un point, un trait minuscule) n'est pas acceptée.
  bool get suffisante {
    var longueur = 0.0;
    for (final t in traits) {
      for (var i = 1; i < t.length; i++) {
        longueur += (t[i] - t[i - 1]).distance;
      }
    }
    return longueur > 80;
  }

  void commencer(Offset p) {
    traits.add([p]);
    notifyListeners();
  }

  void prolonger(Offset p) {
    if (traits.isEmpty) return;
    traits.last.add(p);
    notifyListeners();
  }

  void effacer() {
    traits.clear();
    notifyListeners();
  }

  /// Image PNG (fond blanc, encre foncée), encodée en base64. La largeur est
  /// ramenée à 600 px au plus pour rester légère à envoyer.
  Future<String> versPngBase64() async {
    final echelle = taille.width > 600 ? 600 / taille.width : 1.0;
    final l = (taille.width * echelle).ceil(),
        h = (taille.height * echelle).ceil();
    final enregistreur = ui.PictureRecorder();
    final toile = Canvas(enregistreur)..scale(echelle);
    toile.drawRect(Offset.zero & taille, Paint()..color = Colors.white);
    _dessiner(toile, traits, Couleurs.encre);
    final image = await enregistreur.endRecording().toImage(l, h);
    final octets = await image.toByteData(format: ui.ImageByteFormat.png);
    return base64Encode(octets!.buffer.asUint8List());
  }
}

void _dessiner(Canvas toile, List<List<Offset>> traits, Color encre) {
  final pinceau = Paint()
    ..color = encre
    ..strokeWidth = 3.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final t in traits) {
    if (t.length == 1) {
      toile.drawCircle(t.first, 1.6, pinceau..style = PaintingStyle.fill);
      pinceau.style = PaintingStyle.stroke;
      continue;
    }
    final chemin = Path()..moveTo(t.first.dx, t.first.dy);
    for (var i = 1; i < t.length; i++) {
      // courbe lissée entre les points
      final milieu = (t[i - 1] + t[i]) / 2;
      chemin.quadraticBezierTo(t[i - 1].dx, t[i - 1].dy, milieu.dx, milieu.dy);
    }
    chemin.lineTo(t.last.dx, t.last.dy);
    toile.drawPath(chemin, pinceau);
  }
}

/// La feuille blanche : toujours blanche, même en thème sombre (c'est du papier).
class FeuilleSignature extends StatelessWidget {
  const FeuilleSignature({super.key, required this.controleur, this.mention});

  final ControleurSignature controleur;

  /// Texte sous la ligne, ex. « Awa Houngbo, le 06/12/2026 ».
  final String? mention;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, contraintes) {
        controleur.taille = Size(contraintes.maxWidth, contraintes.maxHeight);
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Couleurs.trait),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: GestureDetector(
              key: const Key('feuille-signature'),
              onPanStart: (d) => controleur.commencer(d.localPosition),
              onPanUpdate: (d) => controleur.prolonger(d.localPosition),
              child: ListenableBuilder(
                listenable: controleur,
                builder: (context, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _PeintreFeuille(
                    controleur.traits,
                    mention,
                    controleur.vide,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PeintreFeuille extends CustomPainter {
  _PeintreFeuille(this.traits, this.mention, this.vide);
  final List<List<Offset>> traits;
  final String? mention;
  final bool vide;

  @override
  void paint(Canvas canvas, Size size) {
    // ligne de signature et croix, comme sur un formulaire papier
    final ligne = Paint()
      ..color = Couleurs.trait
      ..strokeWidth = 1.5;
    final y = size.height * 0.72;
    canvas.drawLine(Offset(24, y), Offset(size.width - 24, y), ligne);
    _texte(canvas, '✕', Offset(26, y - 26), 18, Couleurs.primaire);
    if (mention != null) {
      _texte(canvas, mention!, Offset(24, y + 10), 13, Couleurs.gris);
    }
    if (vide) {
      _texte(
        canvas,
        'Signez ici avec le doigt',
        Offset(size.width / 2 - 95, y - 60),
        16,
        const Color(0xFFA9B4AE),
      );
    }
    _dessiner(canvas, traits, Couleurs.encre);
  }

  void _texte(Canvas c, String t, Offset o, double taille, Color couleur) {
    final p = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(fontSize: taille, color: couleur),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, o);
  }

  @override
  bool shouldRepaint(_PeintreFeuille ancien) => true;
}
