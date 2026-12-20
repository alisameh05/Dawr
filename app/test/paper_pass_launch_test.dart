import 'package:dawr/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  for (final (language, direction, subtitle) in [
    ('ar', TextDirection.rtl, 'إدارة طوابير الانتظار'),
    ('fr', TextDirection.ltr, 'Virtual Queue Management'),
  ]) {
    testWidgets('launch uses $direction and localized copy for $language', (
      tester,
    ) async {
      await pumpDawrApp(
        tester,
        locales: [Locale(language), const Locale('ar', 'EG')],
      );

      final caption = find.text(subtitle);
      expect(caption, findsOneWidget);
      expect(Directionality.of(tester.element(caption)), direction);
      expect(
        find.bySemanticsLabel(language == 'ar' ? 'شعار دور' : 'Dawr logo'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('DAWR')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r'(^|\n)دور($|\n)')), findsWidgets);
      expect(
        tester.getCenter(find.text('DAWR')).dx,
        lessThan(tester.getCenter(find.text('دور')).dx),
      );
    });
  }

  testWidgets('M1 leaves content visible and keeps turning past the splash', (
    tester,
  ) async {
    await tester.pumpWidget(const DawrApp());
    final logo = find.bySemanticsLabel('Dawr logo');
    expect(logo, findsOneWidget);
    expect(tester.getSize(logo).width, greaterThanOrEqualTo(32));
    expect(find.text('Virtual Queue Management'), findsOneWidget);
    final upright = tester.getTopLeft(logo);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final atHandoff = tester.getTopLeft(logo);
    expect(atHandoff, isNot(upright));
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getTopLeft(logo), isNot(atHandoff));
    await tester.pump(const Duration(milliseconds: 180));
    expect(tester.getTopLeft(logo), upright);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(logo), upright);
  });

  testWidgets('M1 is settled on the first frame with reduced motion', (
    tester,
  ) async {
    final platform = tester.binding.platformDispatcher;
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const DawrApp());
    final logo = find.bySemanticsLabel('Dawr logo');
    final upright = tester.getTopLeft(logo);
    expect(find.text('Virtual Queue Management'), findsOneWidget);

    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getTopLeft(logo), upright);
    }
  });

  testWidgets('system bar icons follow the launch surface appearance', (
    tester,
  ) async {
    final platform = tester.binding.platformDispatcher;
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    addTearDown(platform.clearPlatformBrightnessTestValue);
    addTearDown(tester.view.resetPadding);

    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(const DawrApp());
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.dark);
    expect(
      SystemChrome.latestStyle?.systemNavigationBarIconBrightness,
      Brightness.dark,
    );

    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);
    expect(
      SystemChrome.latestStyle?.systemNavigationBarIconBrightness,
      Brightness.light,
    );
    expect(SystemChrome.latestStyle?.statusBarColor, Colors.transparent);
    expect(
      SystemChrome.latestStyle?.systemNavigationBarColor,
      Colors.transparent,
    );
    expect(
      SystemChrome.latestStyle?.systemNavigationBarContrastEnforced,
      false,
    );
  });
}
