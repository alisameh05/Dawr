import 'dart:ui' show CheckedState;

import 'package:dawr/core/core.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (language, expectedFourOfFive) in [('en', '4/5'), ('ar', '٤/٥')]) {
    testWidgets(
      'interactive star rating exposes radiogroup, 48dp targets, gold stars, and $expectedFourOfFive ($language)',
      (tester) async {
        int? selected = 2;
        await _pumpWidget(
          tester,
          language: language,
          child: StatefulBuilder(
            builder: (context, setState) => DawrStarRating(
              value: selected,
              onChanged: (value) => setState(() => selected = value),
            ),
          ),
        );

        for (var star = 1; star <= 5; star++) {
          final finder = find.byKey(Key('star_rating_$star'));
          expect(finder, findsOneWidget);
          final size = tester.getSize(finder);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
          final semantics = tester.getSemantics(finder).getSemanticsData();
          expect(semantics.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
          expect(
            semantics.flagsCollection.isChecked,
            star == 2 ? CheckedState.isTrue : CheckedState.isFalse,
          );
        }

        // Edit selection to 4 stars before submission.
        await tester.tap(find.byKey(const Key('star_rating_4')));
        await tester.pumpAndSettle();
        expect(selected, 4);
        expect(find.text(expectedFourOfFive), findsOneWidget);

        // Filled stars use PaperPassColors.star (#C27803).
        final filledIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('star_rating_4')),
            matching: find.byType(Icon),
          ),
        );
        expect(filledIcon.color, const Color(0xFFC27803));
        expect(filledIcon.icon, Icons.star_rounded);

        final unfilledIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('star_rating_5')),
            matching: find.byType(Icon),
          ),
        );
        expect(unfilledIcon.icon, Icons.star_outline_rounded);
        expect(unfilledIcon.color, PaperPassTheme.light.colorScheme.outline);

        // Keyboard focus moves onto the first star.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'read-only star rating cannot be edited and fits at 2x text ($language)',
      (tester) async {
        var calls = 0;
        await _pumpWidget(
          tester,
          language: language,
          scale: 2,
          child: DawrStarRating(
            value: 5,
            readOnly: true,
            onChanged: (_) => calls++,
          ),
        );

        await tester.tap(find.byKey(const Key('star_rating_1')));
        await tester.pumpAndSettle();
        expect(calls, 0);
        expect(find.text(language == 'ar' ? '٥/٥' : '5/5'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'disabled-but-unsubmitted star rating keeps 48dp targets and Rating label ($language)',
      (tester) async {
        var calls = 0;
        await _pumpWidget(
          tester,
          language: language,
          child: DawrStarRating(
            value: 2,
            enabled: false,
            onChanged: (_) => calls++,
          ),
        );

        for (var star = 1; star <= 5; star++) {
          final size = tester.getSize(find.byKey(Key('star_rating_$star')));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        final groupSemantics = tester
            .getSemantics(find.byType(DawrStarRating))
            .getSemanticsData();
        final expectedLabel = language == 'ar' ? 'التقييم' : 'Rating';
        expect(groupSemantics.label, contains(expectedLabel));
        expect(
          groupSemantics.label,
          isNot(contains(language == 'ar' ? 'المُرسَل' : 'Submitted')),
        );

        await tester.tap(find.byKey(const Key('star_rating_4')));
        await tester.pumpAndSettle();
        expect(calls, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dark appearance renders gold filled and outline unfilled stars ($language)',
      (tester) async {
        await _pumpWidget(
          tester,
          language: language,
          brightness: Brightness.dark,
          child: const DawrStarRating(value: 3),
        );

        final filledIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('star_rating_3')),
            matching: find.byType(Icon),
          ),
        );
        expect(
          filledIcon.color,
          PaperPassTheme.dark.extension<PaperPassColors>()!.star,
        );
        final unfilledIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('star_rating_4')),
            matching: find.byType(Icon),
          ),
        );
        expect(unfilledIcon.color, PaperPassTheme.dark.colorScheme.outline);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<void> _pumpWidget(
  WidgetTester tester, {
  required Widget child,
  String language = 'en',
  Brightness brightness = Brightness.light,
  double scale = 1,
}) async {
  final locale = Locale(language);
  final theme = brightness == Brightness.dark
      ? PaperPassTheme.dark
      : PaperPassTheme.light;
  await tester.pumpWidget(
    MaterialApp(
      theme: PaperPassTypography.localize(theme, locale),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Padding(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: child,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
