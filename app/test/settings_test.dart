import 'dart:ui' show CheckedState, SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

final class _FlakyPreferences implements PreferencesStore {
  _FlakyPreferences({this.failReads = false, this.failWrites = false});

  bool failReads;
  bool failWrites;
  final Map<String, String> values = {};

  @override
  Future<String?> readString(String key) async {
    if (failReads) throw Exception('read failed');
    return values[key];
  }

  @override
  Future<void> writeString(String key, String? value) async {
    if (failWrites) throw Exception('write failed');
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  testWidgets('Settings is reachable from launch and back returns there', (
    tester,
  ) async {
    await pumpDawrApp(tester);
    expect(find.text('Virtual Queue Management'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Virtual Queue Management'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Virtual Queue Management'), findsOneWidget);
  });

  testWidgets('appearance follows the platform or overrides it live', (
    tester,
  ) async {
    await pumpDawrApp(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final group = find.text('Appearance');
    Brightness brightness() => Theme.brightnessOf(tester.element(group));
    final platform = tester.binding.platformDispatcher;

    expect(brightness(), Brightness.light);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
  });

  testWidgets(
    'language changes the open route and both choices survive restart',
    (tester) async {
      final preferences = MemoryPreferences();
      await pumpDawrApp(tester, preferences: preferences);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      for (final label in ['Language', 'Appearance']) {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(label))
              .getSemanticsData()
              .role,
          SemanticsRole.radioGroup,
        );
      }
      final englishBackX = tester.getCenter(find.byTooltip('Back')).dx;
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();

      final arabicTitle = find.text('الإعدادات');
      final arabicContext = tester.element(arabicTitle);
      expect(Directionality.of(arabicContext), TextDirection.rtl);
      expect(find.text('اللغة'), findsOneWidget);
      expect(find.text('المظهر'), findsOneWidget);
      expect(find.text('System'), findsNothing);
      expect(
        tester.getCenter(find.byType(BackButton)).dx,
        greaterThan(englishBackX),
      );
      await tester.tap(find.text('داكن'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('إدارة طوابير الانتظار'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(tester, preferences: preferences);
      expect(find.text('إدارة طوابير الانتظار'), findsOneWidget);
      expect(Theme.brightnessOf(tester.element(arabicTitle)), Brightness.dark);
      await tester.tap(arabicTitle);
      await tester.pumpAndSettle();
      for (final choice in ['العربية', 'داكن']) {
        expect(
          tester
              .getSemantics(find.bySemanticsLabel(choice))
              .getSemanticsData()
              .flagsCollection
              .isChecked,
          CheckedState.isTrue,
        );
      }

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      final englishTitle = find.text('Settings');
      expect(
        Directionality.of(tester.element(englishTitle)),
        TextDirection.ltr,
      );
      expect(find.byTooltip('Back'), findsOneWidget);
    },
  );

  testWidgets('keyboard arrows select a language within its radiogroup', (
    tester,
  ) async {
    await pumpDawrApp(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('اللغة'), findsOneWidget);
    expect(find.text('النظام'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('theme switches immediately when reduced motion is enabled', (
    tester,
  ) async {
    await pumpDawrApp(tester, reduceMotion: true);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    final group = find.text('Appearance');
    await tester.tap(find.text('Dark'));
    await tester.pump();
    expect(
      Theme.of(tester.element(group)).colorScheme.surface,
      PaperPassTheme.dark.colorScheme.surface,
    );

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    await tester.pump();
    await tester.tap(find.text('Light'));
    await tester.pump();
    expect(
      Theme.of(tester.element(group)).colorScheme.surface,
      isNot(Colors.white),
    );
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(group)).colorScheme.surface, Colors.white);
  });

  testWidgets(
    'read failures fall back to OS defaults and failed writes roll back for retry',
    (tester) async {
      final preferences = _FlakyPreferences(failReads: true, failWrites: true);
      await pumpDawrApp(
        tester,
        preferences: preferences,
        locales: const [Locale('en')],
      );
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      expect(
        Theme.brightnessOf(tester.element(find.text('Appearance'))),
        Brightness.light,
      );

      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(find.text('Language'), findsOneWidget);
      expect(
        find.text('We couldn’t save this choice on this device. Try again.'),
        findsOneWidget,
      );
      expect(
        tester
            .getSemantics(find.bySemanticsLabel('English'))
            .getSemanticsData()
            .flagsCollection
            .isChecked,
        CheckedState.isTrue,
      );

      preferences.failWrites = false;
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      expect(find.text('اللغة'), findsOneWidget);
      expect(preferences.values['display.language'], 'ar');
    },
  );
}
