import 'package:flutter/material.dart';

/// DESIGN.md §4 type styles. The font files are bundled variable fonts.
abstract final class PaperPassTypography {
  static const latinFont = 'Plus Jakarta Sans';
  static const arabicFont = 'Alexandria';

  static const identifier = TextStyle(
    fontFamily: latinFont,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 23 / 16,
    fontVariations: [FontVariation('wght', 600)],
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static final displayTicket = identifier.copyWith(
    fontSize: 76,
    height: 80 / 76,
    letterSpacing: -1.5,
    fontWeight: FontWeight.w800,
    fontVariations: const [FontVariation('wght', 800)],
  );
  static final displayTicketCompact = displayTicket.copyWith(
    fontSize: 32,
    height: 36 / 32,
    letterSpacing: -0.5,
  );

  static ThemeData localize(ThemeData theme, Locale locale) {
    final arabic = locale.languageCode == 'ar';

    TextStyle style(double size, FontWeight weight, double en, double ar) =>
        TextStyle(
          fontFamily: arabic ? arabicFont : latinFont,
          fontFamilyFallback: [arabic ? latinFont : arabicFont],
          fontSize: size,
          fontWeight: weight,
          fontVariations: [FontVariation.weight(weight.value.toDouble())],
          height: (arabic ? ar : en) / size,
          letterSpacing: 0,
        );

    final headline = style(24, FontWeight.w700, 32, 36);
    final title = style(18, FontWeight.w700, 26, 28);
    final label = style(16, FontWeight.w600, 23, 26);
    final body = style(16, FontWeight.w400, 23, 26);
    final supporting = style(14, FontWeight.w400, 20, 22);
    final smallLabel = style(13, FontWeight.w600, 18, 21);
    final typography = TextTheme(
      displayLarge: headline,
      displayMedium: headline,
      displaySmall: headline,
      headlineLarge: headline,
      headlineMedium: headline,
      headlineSmall: headline,
      titleLarge: title,
      titleMedium: title,
      titleSmall: title,
      bodyLarge: body,
      bodyMedium: body,
      bodySmall: supporting,
      labelLarge: label,
      labelMedium: smallLabel,
      labelSmall: smallLabel,
    );
    return theme.copyWith(
      textTheme: theme.textTheme.merge(typography),
      primaryTextTheme: theme.primaryTextTheme.merge(typography),
    );
  }
}
