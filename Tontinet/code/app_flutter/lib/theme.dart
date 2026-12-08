/// Identité visuelle de TontiNet : sobre et lisible (maquette Figma « Tontinet »).
///
/// Une couleur d'action (vert TontiNet), un accent orange pour l'action mise en
/// avant, et des couleurs d'état, toujours avec le même sens dans toute
/// l'application :
///   vert   = c'est fait (payé, envoyé) ;
///   orange = en attente (pas encore envoyé) ;
///   rouge  = problème (hors ligne, conflit, refus) ;
///   bleu   = information.
/// Tout le reste est en gris neutre. Grands caractères et zones tactiles
/// larges (plein soleil, une main, téléphones d'entrée de gamme).
library;

import 'package:material_ui/material_ui.dart';

abstract final class Couleurs {
  /// Couleur d'action : boutons, onglet actif, montants.
  static const primaire = Color(0xFF0E7C5A); // vert TontiNet
  static const primaireFonce = Color(0xFF0A5C43); // cartes mises en avant
  static const primaireDoux = Color(0xFFE3F4EC); // fonds d'élément actif

  /// Accent : action principale mise en avant (payer, enregistrer).
  static const accent = Color(0xFFF29A2E);

  static const succes = Color(0xFF1F9D55);
  static const attente = Color(0xFFC77A0A);
  static const alerte = Color(0xFFD1433B);
  static const info = Color(0xFF2F6FDE);

  /// Fonds doux des pastilles d'état (thème clair).
  static const succesDoux = Color(0xFFE4F6EB);
  static const attenteDoux = Color(0xFFFFF3DC);
  static const alerteDoux = Color(0xFFFCE8E6);
  static const infoDoux = Color(0xFFE6EEFC);

  /// Variantes du thème sombre : un peu plus lumineuses, pour garder
  /// le même contraste sur fond foncé.
  static const primaireSombre = Color(0xFF4CC79A);
  static const succesSombre = Color(0xFF5BD08A);
  static const attenteSombre = Color(0xFFF0A940);
  static const alerteSombre = Color(0xFFF07A72);
  static const infoSombre = Color(0xFF7FA8F0);

  /// Feuille de papier (règlement, signature) : toujours blanche.
  static const papier = Colors.white;
  static const encre = Color(0xFF13201A);
  static const trait = Color(0xFFE2E7E3);
  static const gris = Color(0xFF5E6B65);
  static const fond = Color(0xFFF5F7F4);
}

/// Thème clair ou sombre, mêmes couleurs d'état.
/// [gras] : texte plus épais, pour mieux lire en plein soleil.
ThemeData themeTontiNet({
  Brightness luminosite = Brightness.light,
  bool gras = false,
}) {
  final sombre = luminosite == Brightness.dark;
  final fond = sombre ? const Color(0xFF0F1513) : Couleurs.fond;
  final carte = sombre ? const Color(0xFF18201C) : Colors.white;
  final bordure = sombre ? const Color(0xFF26302B) : Couleurs.trait;
  final encre = sombre ? const Color(0xFFEEF3F0) : Couleurs.encre;
  final attenue = sombre ? const Color(0xFF9AA8A1) : Couleurs.gris;
  final primaire = sombre ? Couleurs.primaireSombre : Couleurs.primaire;
  final schema = ColorScheme.fromSeed(
    seedColor: Couleurs.primaire,
    brightness: luminosite,
    primary: primaire,
    onPrimary: sombre ? const Color(0xFF06231A) : Colors.white,
    secondary: primaire,
    tertiary: Couleurs.accent,
    surface: fond,
    onSurface: encre,
    onSurfaceVariant: attenue,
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
      // carte blanche, fin liseré gris-vert (maquette)
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: bordure),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: textes.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: primaire,
        textStyle: textes.labelLarge?.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        side: BorderSide(color: bordure),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: carte,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: bordure),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: bordure),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: primaire, width: 1.5),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primaire,
      foregroundColor: sombre ? const Color(0xFF06231A) : Colors.white,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    // Puces de choix (tontines, filtres) : vert doux quand choisies.
    chipTheme: ChipThemeData(
      selectedColor: sombre
          ? Couleurs.primaireSombre.withValues(alpha: 0.16)
          : Couleurs.primaireDoux,
      side: BorderSide(color: bordure),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
    ),
    // Choix segmentés (« J'ai un compte » / « Première fois ») : même style.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: bordure)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (etats) => etats.contains(WidgetState.selected)
              ? (sombre
                    ? Couleurs.primaireSombre.withValues(alpha: 0.16)
                    : Couleurs.primaireDoux)
              : carte,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (etats) => etats.contains(WidgetState.selected)
              ? (sombre ? primaire : Couleurs.primaireFonce)
              : encre,
        ),
      ),
    ),
    // Onglet actif : icône et libellé verts, sans pastille (maquette).
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: carte,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith(
        (etats) => IconThemeData(
          color: etats.contains(WidgetState.selected) ? primaire : attenue,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (etats) => textes.labelMedium?.copyWith(
          color: etats.contains(WidgetState.selected) ? primaire : attenue,
          fontWeight: etats.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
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
  Color get info => _sombre ? Couleurs.infoSombre : Couleurs.info;

  /// Accent orange : action principale mise en avant.
  Color get accent => Couleurs.accent;

  /// Fond doux d'un élément actif (onglet, ligne choisie).
  Color get primaireDoux => _sombre
      ? Couleurs.primaireSombre.withValues(alpha: 0.16)
      : Couleurs.primaireDoux;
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
  const Avatar(
    this.nom, {
    super.key,
    this.rayon = 24,
    this.grise = false,
    this.plein = false,
  });

  final String nom;
  final double rayon;
  final bool grise;

  /// Fond plein et initiales blanches (en-tête d'un profil).
  final bool plein;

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
      backgroundColor: plein ? couleur : couleur.withValues(alpha: 0.12),
      child: Text(
        initiales,
        style: TextStyle(
          color: plein ? Colors.white : couleur,
          fontWeight: FontWeight.w700,
          fontSize: rayon * 0.75,
        ),
      ),
    );
  }
}
