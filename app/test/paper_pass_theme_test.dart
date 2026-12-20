import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (brightness, language, canvas, font, lineHeight) in [
    (Brightness.light, 'en', Colors.white, 'Plus Jakarta Sans', 23 / 16),
    (Brightness.dark, 'ar', const Color(0xFF121212), 'Alexandria', 26 / 16),
  ]) {
    testWidgets('launch follows $brightness and $language typography', (
      tester,
    ) async {
      final platform = tester.binding.platformDispatcher;
      platform.platformBrightnessTestValue = brightness;
      platform.localesTestValue = [Locale(language)];
      addTearDown(platform.clearPlatformBrightnessTestValue);
      addTearDown(platform.clearLocalesTestValue);

      await tester.pumpWidget(const DawrApp());
      final context = tester.element(
        find.byKey(const Key('dawr_launch_marker')),
      );
      final theme = Theme.of(context);

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, brightness);
      expect(theme.colorScheme.surface, canvas);
      expect(theme.colorScheme.primary, const Color(0xFFFF385C));
      expect(theme.colorScheme.surfaceTint, Colors.transparent);
      final text = theme.textTheme;
      final arabic = language == 'ar';
      for (final (style, size, weight, height) in [
        (
          text.headlineLarge!,
          24.0,
          FontWeight.w700,
          arabic ? 36 / 24 : 32 / 24,
        ),
        (text.titleMedium!, 18.0, FontWeight.w700, arabic ? 28 / 18 : 26 / 18),
        (text.labelLarge!, 16.0, FontWeight.w600, lineHeight),
        (text.bodyMedium!, 16.0, FontWeight.w400, lineHeight),
        (text.bodySmall!, 14.0, FontWeight.w400, arabic ? 22 / 14 : 20 / 14),
        (text.labelSmall!, 13.0, FontWeight.w600, arabic ? 21 / 13 : 18 / 13),
      ]) {
        expect(style.fontFamily, font);
        expect(style.fontSize, size);
        expect(style.fontWeight, weight);
        expect(style.height, height);
      }

      final scheme = theme.colorScheme;
      final colors = theme.extension<PaperPassColors>()!;
      for (final (label, foreground, background) in [
        ('body on canvas', scheme.onSurface, scheme.surface),
        ('body on group', scheme.onSurface, scheme.surfaceContainer),
        ('muted on canvas', scheme.onSurfaceVariant, scheme.surface),
        ('muted on group', scheme.onSurfaceVariant, scheme.surfaceContainer),
        ('primary label', scheme.onPrimary, scheme.primary),
        (
          'pressed primary label',
          colors.onPrimaryPressed,
          colors.primaryPressed,
        ),
        ('Pass label', colors.onPass, colors.pass),
        ('Pass secondary label', colors.passMuted, colors.pass),
        ('Pass number', scheme.primary, colors.pass),
        ('success label', colors.onSuccess, colors.success),
        ('warning label', colors.onWarning, colors.warning),
        ('filled destructive label', scheme.onError, scheme.error),
        ('outlined destructive label', scheme.error, scheme.surface),
        ('destructive on group', scheme.error, scheme.surfaceContainer),
      ]) {
        expect(
          _contrast(foreground, background),
          greaterThanOrEqualTo(4.5),
          reason: label,
        );
      }
      for (final (label, foreground, background) in [
        ('control on canvas', scheme.outline, scheme.surface),
        ('control on group', scheme.outline, scheme.surfaceContainer),
        ('coral logo and marker', scheme.primary, scheme.surface),
        ('coral marker on group', scheme.primary, scheme.surfaceContainer),
        ('rating star on canvas', colors.star, scheme.surface),
        ('rating star on group', colors.star, scheme.surfaceContainer),
      ]) {
        expect(
          _contrast(foreground, background),
          greaterThanOrEqualTo(3),
          reason: label,
        );
      }
      for (final surface in [
        scheme.surface,
        scheme.surfaceContainer,
        scheme.primary,
        colors.pass,
      ]) {
        final focus = PaperPassTheme.focusColorsFor(surface);
        expect(_contrast(focus.ring, surface), greaterThanOrEqualTo(3));
        expect(_contrast(focus.ring, focus.gap), greaterThanOrEqualTo(3));
      }
    });
  }

  test(
    'Latin identifier typography uses tabular figures at both Ticket sizes',
    () {
      for (final (style, size, lineHeight, tracking) in [
        (PaperPassTypography.displayTicket, 76.0, 80.0, -1.5),
        (PaperPassTypography.displayTicketCompact, 32.0, 36.0, -0.5),
      ]) {
        expect(style.fontFamily, 'Plus Jakarta Sans');
        expect(
          style.fontFeatures!.map((feature) => feature.feature),
          contains('tnum'),
        );
        expect(style.fontWeight, FontWeight.w800);
        expect(style.fontSize, size);
        expect(style.height, lineHeight / size);
        expect(style.letterSpacing, tracking);
      }
    },
  );
}

double _contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return a > b ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
}
