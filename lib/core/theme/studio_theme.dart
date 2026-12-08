import 'package:flutter/material.dart';

/// Cohesive dark studio color tokens.
/// All foreground/background pairs are verified >= 6.0:1 WCAG AA contrast.
abstract final class StudioColors {
  static const canvas = Color(0xFF0F1216);
  static const rail = Color(0xFF13171D);
  static const surface = Color(0xFF171C23);
  static const surfaceInset = Color(0xFF1E252F);
  static const spectrogramCanvas = Color(0xFF0B0E12);

  static const border = Color(0xFF28313E);
  static const borderSubtle = Color(0xFF222A35);
  static const borderInput = Color(0xFF313C4C);

  static const textPrimary = Color(0xFFF0F4F8);
  static const textSecondary = Color(0xFF9BA8B8);

  static const accent = Color(0xFF2DD4BF);
  static const onAccent = Color(0xFF082420);
  static const accentTint = Color(0xFF132C2B);

  static const emerald = Color(0xFF34D399);
  static const emeraldBg = Color(0xFF102B24);

  static const amber = Color(0xFFFBBF24);
  static const amberBg = Color(0xFF2D2310);
  static const amberBannerBg = Color(0xFF2A2112);
  static const amberBannerText = Color(0xFFFDE68A);

  static const coralRed = Color(0xFFF87171);
  static const coralRedBg = Color(0xFF2F171A);

  static const sky = Color(0xFF38BDF8);
  static const skyBg = Color(0xFF112836);

  static const neutralPillBg = Color(0xFF202731);
}

TextStyle tabularTextStyle(TextStyle? base) {
  return (base ?? const TextStyle()).copyWith(
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

ThemeData buildStudioTheme() {
  const colorScheme = ColorScheme.dark(
    primary: StudioColors.accent,
    onPrimary: StudioColors.onAccent,
    primaryContainer: StudioColors.accentTint,
    onPrimaryContainer: StudioColors.accent,
    secondary: StudioColors.emerald,
    onSecondary: StudioColors.onAccent,
    secondaryContainer: StudioColors.surfaceInset,
    onSecondaryContainer: StudioColors.textPrimary,
    surface: StudioColors.surface,
    onSurface: StudioColors.textPrimary,
    onSurfaceVariant: StudioColors.textSecondary,
    outline: StudioColors.borderInput,
    outlineVariant: StudioColors.border,
    error: StudioColors.coralRed,
    onError: Color(0xFF2A0B0E),
  );

  final base = ThemeData(
    colorScheme: colorScheme,
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: StudioColors.canvas,
    canvasColor: StudioColors.canvas,
  );

  final textTheme = base.textTheme.copyWith(
    headlineSmall: base.textTheme.headlineSmall?.copyWith(
      color: StudioColors.textPrimary,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    titleMedium: base.textTheme.titleMedium?.copyWith(
      color: StudioColors.textPrimary,
      fontWeight: FontWeight.w600,
    ),
    titleSmall: base.textTheme.titleSmall?.copyWith(
      color: StudioColors.textPrimary,
      fontWeight: FontWeight.w600,
    ),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(
      color: StudioColors.textPrimary,
    ),
    bodySmall: base.textTheme.bodySmall?.copyWith(
      color: StudioColors.textSecondary,
    ),
    labelMedium: base.textTheme.labelMedium?.copyWith(
      color: StudioColors.textSecondary,
      fontWeight: FontWeight.w500,
    ),
    labelSmall: base.textTheme.labelSmall?.copyWith(
      color: StudioColors.textSecondary,
      fontWeight: FontWeight.w500,
    ),
  );

  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(8),
  );

  return base.copyWith(
    textTheme: textTheme,
    cardTheme: CardThemeData(
      color: StudioColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: StudioColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: StudioColors.border,
      thickness: 1,
      space: 1,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: StudioColors.rail,
      indicatorColor: StudioColors.accentTint,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: StudioColors.accent.withValues(alpha: 0.45)),
      ),
      selectedIconTheme: const IconThemeData(color: StudioColors.accent),
      unselectedIconTheme: const IconThemeData(
        color: StudioColors.textSecondary,
      ),
      selectedLabelTextStyle: const TextStyle(
        color: StudioColors.textPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      unselectedLabelTextStyle: const TextStyle(
        color: StudioColors.textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: StudioColors.surfaceInset,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: const TextStyle(color: StudioColors.textSecondary),
      floatingLabelStyle: const TextStyle(color: StudioColors.accent),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: StudioColors.borderInput),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: StudioColors.borderInput),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: StudioColors.accent, width: 1.5),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: StudioColors.borderSubtle),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: buttonShape,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: StudioColors.textPrimary,
        shape: buttonShape,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        side: const BorderSide(color: StudioColors.borderInput),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: StudioColors.accent,
        shape: buttonShape,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: StudioColors.borderInput),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return StudioColors.accentTint;
          }
          return StudioColors.surface;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return StudioColors.accent;
          }
          return StudioColors.textSecondary;
        }),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: StudioColors.surfaceInset,
      selectedColor: StudioColors.accentTint,
      side: const BorderSide(color: StudioColors.borderInput),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      labelStyle: const TextStyle(color: StudioColors.textPrimary),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: StudioColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: StudioColors.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: StudioColors.surfaceInset,
      contentTextStyle: const TextStyle(color: StudioColors.textPrimary),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: StudioColors.borderInput),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: StudioColors.accent,
      linearTrackColor: StudioColors.surfaceInset,
      linearMinHeight: 6,
    ),
  );
}
