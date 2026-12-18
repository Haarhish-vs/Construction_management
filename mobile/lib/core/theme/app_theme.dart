import 'package:flutter/material.dart';

import 'app_colors.dart';

abstract final class AppFonts {
  static const heading = 'Montserrat';
  static const body = 'Inter';

  /// Both fonts are variable files, so the weight is set on the `wght` axis as well.
  static TextStyle style(String family, double size, FontWeight weight, [Color color = AppColors.ink]) => TextStyle(
    fontFamily: family,
    fontSize: size,
    fontWeight: weight,
    fontVariations: [FontVariation.weight(weight.value.toDouble())],
    color: color,
  );
}

abstract final class AppTheme {
  static const radius = 12.0;
  static const cardRadius = 16.0;

  static ThemeData light() {
    TextStyle h(double size, FontWeight weight) => AppFonts.style(AppFonts.heading, size, weight);
    TextStyle b(double size, FontWeight weight, [Color color = AppColors.ink]) =>
        AppFonts.style(AppFonts.body, size, weight, color);

    final text = TextTheme(
      displayLarge: h(40, FontWeight.w700),
      displayMedium: h(34, FontWeight.w700),
      displaySmall: h(28, FontWeight.w700),
      headlineLarge: h(26, FontWeight.w700),
      headlineMedium: h(22, FontWeight.w700),
      headlineSmall: h(20, FontWeight.w700),
      titleLarge: h(18, FontWeight.w700),
      titleMedium: h(16, FontWeight.w600),
      titleSmall: h(14, FontWeight.w600),
      bodyLarge: b(16, FontWeight.w400),
      bodyMedium: b(14, FontWeight.w400),
      bodySmall: b(12, FontWeight.w400, AppColors.muted),
      labelLarge: b(14, FontWeight.w600),
      labelMedium: b(12, FontWeight.w500),
      labelSmall: b(11, FontWeight.w500, AppColors.muted),
    );

    OutlineInputBorder outline(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(color: color, width: width),
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    final buttonText = AppFonts.style(AppFonts.heading, 16, FontWeight.w700);
    Color tabColor(Set<WidgetState> states) =>
        states.contains(WidgetState.selected) ? AppColors.gold : AppColors.mutedOnNavy;

    return ThemeData(
      colorScheme: const ColorScheme.light(
        primary: AppColors.navy,
        onPrimary: AppColors.surface,
        secondary: AppColors.gold,
        onSecondary: AppColors.navy,
        surface: AppColors.surface,
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.muted,
        outline: AppColors.border,
        error: AppColors.danger,
      ),
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: AppFonts.body,
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.navy,
        foregroundColor: AppColors.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(24))),
        titleTextStyle: AppFonts.style(AppFonts.heading, 20, FontWeight.w700, AppColors.surface),
      ),
      cardTheme: CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(cardRadius)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.gold,
          foregroundColor: AppColors.navy, // text on gold is always navy
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.ink,
          backgroundColor: AppColors.surface,
          side: const BorderSide(color: AppColors.border),
          minimumSize: const Size.fromHeight(52),
          shape: shape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.goldDeep)),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: b(16, FontWeight.w400, AppColors.muted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: outline(AppColors.border),
        enabledBorder: outline(AppColors.border),
        focusedBorder: outline(AppColors.goldDeep, 1.5),
        errorBorder: outline(AppColors.danger),
        focusedErrorBorder: outline(AppColors.danger, 1.5),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.gold,
        linearTrackColor: AppColors.border,
      ),
      dividerTheme: const DividerThemeData(color: AppColors.border),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surface,
        selectedColor: AppColors.gold,
        side: const BorderSide(color: AppColors.border),
        shape: shape,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppColors.navy,
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(color: tabColor(states))),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => b(12, FontWeight.w500, tabColor(states))),
      ),
    );
  }
}
