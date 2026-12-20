import 'dart:io';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  // The Windows and Linux engines rasterize these bundled fonts differently.
  // Exact platform references preserve sensitivity to small visual changes.
  final references = 'goldens/${Platform.operatingSystem}';

  setUpAll(() async {
    for (final (family, file) in [
      (PaperPassTypography.latinFont, 'assets/fonts/PlusJakartaSans.ttf'),
      (PaperPassTypography.arabicFont, 'assets/fonts/Alexandria.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(file));
      await loader.load();
    }
    await const SvgAssetLoader(DawrLogo.asset).loadBytes(null);
  });

  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1, 2]) {
        final variant = '${brightness.name}_${language}_${scale}x';
        testWidgets('Paper Pass launch and buttons at $variant', (
          tester,
        ) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );

          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/launch_$variant.png'),
          );

          await pushDawrScreen(tester, const _ButtonPreview());
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/buttons_$variant.png'),
          );
          expect(tester.takeException(), isNull);
        });

        testWidgets('Settings at $variant', (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );

          await tester.tap(
            find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
          );
          await tester.pumpAndSettle();
          expect(
            find.text(language == 'ar' ? 'داكن' : 'Dark').hitTestable(),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/settings_$variant.png'),
          );
        });

        testWidgets('Maintenance gate at $variant', (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
            build: const BuildInformation(number: 1),
            startupConfig: FakeStartupConfigRepository(
              activated: const StartupConfig(
                maintenanceEnabled: true,
                maintenanceMessageAr:
                    'التطبيق تحت الصيانة حالياً، سنعود قريباً.',
                maintenanceMessageEn: 'DAWR is currently under maintenance. Please check back shortly.',
                minSupportedBuildNumber: 4,
                updateDownloadUrl:
                    'https://github.com/alisameh05/Dawr/releases/latest',
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/maintenance_$variant.png'),
          );
        });

        testWidgets('Update required gate at $variant', (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
            build: const BuildInformation(number: 1),
            startupConfig: FakeStartupConfigRepository(
              activated: const StartupConfig(
                maintenanceEnabled: false,
                maintenanceMessageAr: 'صيانة',
                maintenanceMessageEn: 'Maintenance',
                minSupportedBuildNumber: 4,
                updateDownloadUrl:
                    'https://github.com/alisameh05/Dawr/releases/latest',
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/update_required_$variant.png'),
          );
        });
      }
    }
  }
}

class _ButtonPreview extends StatelessWidget {
  const _ButtonPreview();

  @override
  Widget build(BuildContext context) {
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(PaperPassMetrics.pageMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DawrPrimaryButton(
                  label: arabic ? 'انضم إلى الطابور' : 'Join the queue',
                  onPressed: _noop,
                ),
                const SizedBox(height: PaperPassMetrics.md),
                DawrSecondaryButton(
                  label: arabic ? 'العودة' : 'Go back',
                  onPressed: _noop,
                ),
                const SizedBox(height: PaperPassMetrics.lg),
                DawrDestructiveButton(
                  label: arabic ? 'غادر الطابور' : 'Leave the queue',
                  onPressed: _noop,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static void _noop() {}
}
