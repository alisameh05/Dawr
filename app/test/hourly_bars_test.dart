import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final language in ['en', 'ar']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'renders all 24 Cairo hours with zeros and exposes hour+count on tap and focus ($language, ${brightness.name})',
        (tester) async {
          final locale = Locale(language);
          final theme = brightness == Brightness.dark
              ? PaperPassTheme.dark
              : PaperPassTheme.light;

          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 884);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          await tester.pumpWidget(
            MaterialApp(
              theme: PaperPassTypography.localize(theme, locale),
              locale: locale,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(PaperPassMetrics.pageMargin),
                    child: DawrHourlyBars(hourlyCounts: {'09': 3, '14': 5}),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // All 24 Cairo hours exist including zero-count hours.
          for (var hour = 0; hour < 24; hour++) {
            final key = 'hourly_bar_${hour.toString().padLeft(2, '0')}';
            expect(find.byKey(Key(key)), findsOneWidget);
          }

          // Tap a zero-count hour (03).
          await tester.tap(find.byKey(const Key('hourly_bar_03')));
          await tester.pumpAndSettle();
          expect(
            find.text(
              language == 'ar' ? '٠٣:٠٠ — ٠ تذكرة' : '03:00 — 0 served',
            ),
            findsOneWidget,
          );

          // Focus a non-zero hour (14) directly via its FocusNode.
          final bar14 = find.byKey(const Key('hourly_bar_14'));
          final focus = tester.widget<Focus>(
            find.descendant(of: bar14, matching: find.byType(Focus)).first,
          );
          focus.focusNode?.requestFocus();
          await tester.pumpAndSettle();
          expect(
            find.text(
              language == 'ar' ? '١٤:٠٠ — ٥ تذكرة' : '14:00 — 5 served',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
