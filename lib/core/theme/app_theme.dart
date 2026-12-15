import 'package:material_ui/material_ui.dart';

/// Palette from DESIGN.md: dark only, orange accent, semantic status colours.
abstract final class AppColors {
  static const background = Color(0xFF0F1115);
  static const surface = Color(0xFF1A1D23);
  static const surfaceHigh = Color(0xFF262A31);
  static const accent = Color(0xFFFF7A1A);
  static const onAccent = Color(0xFF2A1200);
  static const textPrimary = Color(0xFFE6E8EB);
  static const textMuted = Color(0xFF9AA0A8);
  static const success = Color(0xFF4ADE80);
  static const warning = Color(0xFFF5B942);
  static const danger = Color(0xFFF87171);

  /// Chart marks: the accent a step deeper, and its ramp for the heatmap
  /// (few → many). Checked against [surface] for contrast and even steps.
  static const chart = Color(0xFFEE6F14);
  static const heat = [Color(0xFF7A3F14), Color(0xFFB4571A), chart];
}

abstract final class AppTheme {
  /// Minimum height for primary tap targets (thumb-friendly, see DESIGN.md).
  static const double tapTarget = 56;
  static const double radius = 12;

  /// Numbers: Oswald (bundled variable font) with tabular figures so digits
  /// don't jump while they change. The weight is set on the font's `wght`
  /// axis, which `fontWeight` alone does not reliably do.
  static const numbers = TextStyle(
    fontFamily: 'Oswald',
    fontWeight: FontWeight.w500,
    fontVariations: [FontVariation.weight(500)],
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static ThemeData dark() {
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppColors.accent,
          onPrimary: AppColors.onAccent,
          surface: AppColors.background,
          onSurface: AppColors.textPrimary,
          onSurfaceVariant: AppColors.textMuted,
          surfaceContainer: AppColors.surface,
          surfaceContainerHigh: AppColors.surfaceHigh,
          error: AppColors.danger,
        );

    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
    );

    return ThemeData(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.background,
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: rounded,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(tapTarget),
          shape: rounded,
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.background,
        indicatorColor: AppColors.surfaceHigh,
      ),
    );
  }
}
