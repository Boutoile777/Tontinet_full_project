/// Identité visuelle de TontiNet : sobre et lisible.
///
/// Une seule couleur d'action (bleu) et trois couleurs d'état, toujours avec
/// le même sens dans toute l'application :
///   vert   = c'est fait (payé, envoyé) ;
///   orange = en attente (pas encore envoyé) ;
///   rouge  = problème (hors ligne, conflit, refus).
/// Tout le reste est en gris neutre. Grands caractères et zones tactiles
/// larges (plein soleil, une main, téléphones d'entrée de gamme).
library;

import 'package:material_ui/material_ui.dart';

abstract final class Couleurs {
  /// Couleur d'action : boutons, onglet actif, montants.
  static const primaire = Color(0xFF4A6582); // bleu ardoise, doux

  static const succes = Color(0xFF4E8A68);
  static const attente = Color(0xFFBF8A45);
  static const alerte = Color(0xFFBE5F58);

  /// Variantes du thème sombre : un peu plus lumineuses et saturées, pour garder
  /// le même contraste sur fond foncé.
  static const primaireSombre = Color(0xFF8AB0DC);
  static const succesSombre = Color(0xFF6FCB95);
  static const attenteSombre = Color(0xFFE8B160);
  static const alerteSombre = Color(0xFFEC8278);

  /// Feuille de papier (règlement, signature) : toujours blanche.
  static const papier = Colors.white;
  static const encre = Color(0xFF1F2933);
  static const trait = Color(0xFFECEDEF);
  static const gris = Color(0xFF6B7280);
}

/// Thème clair ou sombre, mêmes couleurs d'état.
/// [gras] : texte plus épais, pour mieux lire en plein soleil.
ThemeData themeTontiNet({
  Brightness luminosite = Brightness.light,
  bool gras = false,
}) {
  final sombre = luminosite == Brightness.dark;
  final fond = sombre ? const Color(0xFF15171A) : const Color(0xFFF4F5F6);
  final carte = sombre ? const Color(0xFF1E2125) : Colors.white;
  final bordure = sombre ? const Color(0xFF2A2D32) : Couleurs.trait;
  final encre = sombre ? const Color(0xFFF3F4F6) : Couleurs.encre;
  final schema = ColorScheme.fromSeed(
    seedColor: Couleurs.primaire,
    brightness: luminosite,
    primary: sombre ? Couleurs.primaireSombre : Couleurs.primaire,
    onPrimary: sombre ? const Color(0xFF0E1A28) : Colors.white,
    secondary: sombre ? Couleurs.primaireSombre : Couleurs.primaire,
    tertiary: sombre ? Couleurs.primaireSombre : Couleurs.primaire,
    surface: fond,
    onSurface: encre,
    onSurfaceVariant: sombre ? const Color(0xFF9CA3AF) : Couleurs.gris,
    surfaceContainerLowest: carte,
    outlineVariant: bordure,
    error: sombre ? Couleurs.alerteSombre : Couleurs.alerte,
  );
  final base = ThemeData(colorScheme: schema, useMaterial3: true);
  var textes = base.textTheme.apply(bodyColor: encre, displayColor: encre);
  if (gras) {
    TextStyle? g(TextStyle? t) => t?.copyWith(
      fontWeight: FontWeight(
        ((t.fontWeight ?? FontWeight.w400).value + 200).clamp(100, 900),
      ),
    );
    textes = textes.copyWith(
      bodySmall: g(textes.bodySmall),
      bodyMedium: g(textes.bodyMedium),
      bodyLarge: g(textes.bodyLarge),
      titleSmall: g(textes.titleSmall),
      titleMedium: g(textes.titleMedium),
      labelLarge: g(textes.labelLarge),
    );
  }
  return base.copyWith(
    scaffoldBackgroundColor: fond,
    textTheme: textes,
    appBarTheme: AppBarTheme(
      backgroundColor: fond,
      foregroundColor: encre,
      elevation: 0,
      scrolledUnderElevation: 0,
      // Dérivés du thème de texte : même police que le reste de l'application.
      titleTextStyle: textes.titleLarge?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: encre,
      ),
    ),
    cardTheme: CardThemeData(
      color: carte,
      elevation: 0,
      margin: EdgeInsets.zero,
      // pas de bordure : la carte blanche se détache du fond gris
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: textes.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: textes.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: bordure),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: carte,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: sombre ? Couleurs.primaireSombre : Couleurs.primaire,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: carte,
      indicatorColor: (sombre ? Couleurs.primaireSombre : Couleurs.primaire)
          .withValues(alpha: sombre ? 0.18 : 0.10),
      height: 72,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: fond,
      showDragHandle: true,
    ),
    dialogTheme: DialogThemeData(backgroundColor: fond),
  );
}

/// Couleurs qui changent avec le thème (clair / sombre).
extension CouleursDuTheme on BuildContext {
  /// Fond des cartes et des lignes de liste.
  Color get carte => Theme.of(this).colorScheme.surfaceContainerLowest;

  /// Texte secondaire.
  Color get attenue => Theme.of(this).colorScheme.onSurfaceVariant;

  /// Bordures discrètes.
  Color get bordure => Theme.of(this).colorScheme.outlineVariant;

  bool get _sombre => Theme.of(this).brightness == Brightness.dark;

  /// Couleur d'action et couleurs d'état, selon le thème (clair / sombre).
  Color get primaire => _sombre ? Couleurs.primaireSombre : Couleurs.primaire;
  Color get succes => _sombre ? Couleurs.succesSombre : Couleurs.succes;
  Color get attente => _sombre ? Couleurs.attenteSombre : Couleurs.attente;
  Color get alerte => _sombre ? Couleurs.alerteSombre : Couleurs.alerte;
}

/// « 20000 » → « 20 000 F ».
String francs(int montant) {
  final s = montant.abs().toString();
  final b = StringBuffer(montant < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(' '); // espace fine insécable
    b.write(s[i]);
  }
  return '$b F';
}

/// Code de reçu lisible : début de l'identifiant unique, « 4B27-C7CE ».
String codeRecu(String id) {
  final h = id.replaceAll('-', '').toUpperCase();
  return h.length < 8 ? h : '${h.substring(0, 4)}-${h.substring(4, 8)}';
}

/// Avatar rond avec les initiales du membre.
class Avatar extends StatelessWidget {
  const Avatar(this.nom, {super.key, this.rayon = 24, this.grise = false});

  final String nom;
  final double rayon;
  final bool grise;

  @override
  Widget build(BuildContext context) {
    final mots = nom
        .trim()
        .split(RegExp(r'\s+'))
        .where((m) => m.isNotEmpty)
        .toList();
    final initiales = mots.isEmpty
        ? '?'
        : (mots.length == 1
                  ? mots.first.substring(0, 1)
                  : '${mots[0][0]}${mots[1][0]}')
              .toUpperCase();
    // Une seule teinte : l'initiale suffit à distinguer les membres.
    final couleur = grise ? Couleurs.gris : context.primaire;
    return CircleAvatar(
      radius: rayon,
      backgroundColor: couleur.withValues(alpha: 0.12),
      child: Text(
        initiales,
        style: TextStyle(
          color: couleur,
          fontWeight: FontWeight.w700,
          fontSize: rayon * 0.75,
        ),
      ),
    );
  }
}
