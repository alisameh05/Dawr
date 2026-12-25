import 'dart:async';
import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

final class _RecordingLinkLauncher implements ExternalLinkLauncher {
  _RecordingLinkLauncher({this.result = true});

  bool result;
  final List<Uri> launched = [];

  @override
  Future<bool> openExternalHttps(Uri uri) async {
    launched.add(uri);
    return result;
  }
}

final class _ThrowingStartupConfigRepository
    implements StartupConfigRepository {
  @override
  Future<StartupConfig> fetchStartupConfig() async {
    throw StateError('unexpected remote config failure');
  }
}

void main() {
  const maintenanceConfig = StartupConfig(
    maintenanceEnabled: true,
    maintenanceMessageAr: 'نجري صيانة قصيرة الآن وسنعود بعد دقائق.',
    maintenanceMessageEn:
        'We are doing quick maintenance and will be back soon.',
    minSupportedBuildNumber: 5,
    updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
  );

  const updateConfig = StartupConfig(
    maintenanceEnabled: false,
    maintenanceMessageAr: 'صيانة',
    maintenanceMessageEn: 'Maintenance',
    minSupportedBuildNumber: 4,
    updateDownloadUrl: 'https://github.com/alisameh05/Dawr/releases/latest',
  );

  group('maintenance gate', () {
    for (final (language, direction, expectedMessage, badge, settingsLabel) in [
      (
        'en',
        TextDirection.ltr,
        maintenanceConfig.maintenanceMessageEn,
        'Maintenance',
        'Settings',
      ),
      (
        'ar',
        TextDirection.rtl,
        maintenanceConfig.maintenanceMessageAr,
        'صيانة',
        'الإعدادات',
      ),
    ]) {
      testWidgets(
        'blocks all routes and wins over minimum build in $language',
        (tester) async {
          final repo = FakeStartupConfigRepository(
            activated: maintenanceConfig,
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            build: const BuildInformation(number: 1),
            startupConfig: repo,
          );

          expect(find.text(expectedMessage), findsOneWidget);
          expect(find.text(badge), findsOneWidget);
          expect(
            Directionality.of(tester.element(find.text(expectedMessage))),
            direction,
          );
          expect(
            find.bySemanticsLabel(language == 'ar' ? 'شعار دور' : 'Dawr logo'),
            findsOneWidget,
          );
          // Maintenance must win over update gate and expose no other route.
          expect(find.text(settingsLabel), findsNothing);
          expect(find.byType(Navigator), findsNothing);
          expect(find.byKey(const Key('dawr_launch_marker')), findsNothing);
          expect(
            find.text(language == 'ar' ? 'تحديث التطبيق' : 'Update app'),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'hides an already-open route when maintenance activates on refresh',
      (tester) async {
        final repo = FakeStartupConfigRepository(
          activated: StartupConfig.defaults,
        );
        await pumpDawrApp(tester, startupConfig: repo);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Language'), findsOneWidget);

        repo.setActivated(maintenanceConfig);
        final context = tester.element(find.text('Language'));
        ProviderScope.containerOf(context).invalidate(startupConfigProvider);
        await tester.pumpAndSettle();

        expect(
          find.text(maintenanceConfig.maintenanceMessageEn),
          findsOneWidget,
        );
        expect(find.text('Language'), findsNothing);
        expect(find.byType(Navigator), findsNothing);
      },
    );

    testWidgets(
      'shows polite feedback while still blocked and enters once cleared',
      (tester) async {
        final repo = FakeStartupConfigRepository(activated: maintenanceConfig);
        await pumpDawrApp(tester, startupConfig: repo);

        await tester.tap(find.text('Check again'));
        await tester.pumpAndSettle();
        expect(
          find.text('Still under maintenance. Checked just now.'),
          findsOneWidget,
        );

        repo.setActivated(StartupConfig.defaults);
        await tester.tap(find.text('Check again'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
      },
    );
  });

  group('minimum build gate', () {
    for (final (language, direction, updateLabel, expectedUrlLabel) in [
      ('en', TextDirection.ltr, 'Update app', 'Official download link'),
      ('ar', TextDirection.rtl, 'تحديث التطبيق', 'رابط التحميل الرسمي'),
    ]) {
      testWidgets(
        'blocks below minimum build and launches update link in $language',
        (tester) async {
          final launcher = _RecordingLinkLauncher();
          final repo = FakeStartupConfigRepository(activated: updateConfig);
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            build: const BuildInformation(number: 3),
            startupConfig: repo,
            linkLauncher: launcher,
          );

          expect(find.text(expectedUrlLabel), findsOneWidget);
          expect(find.text(updateConfig.updateDownloadUrl), findsOneWidget);
          expect(
            Directionality.of(
              tester.element(find.text(updateConfig.updateDownloadUrl)),
            ),
            TextDirection.ltr,
          );
          expect(
            Directionality.of(tester.element(find.text(expectedUrlLabel))),
            direction,
          );
          expect(find.byType(Navigator), findsNothing);
          expect(find.byKey(const Key('dawr_launch_marker')), findsNothing);

          final updateButton = find.widgetWithText(FilledButton, updateLabel);
          expect(tester.getSize(updateButton).height, greaterThanOrEqualTo(48));
          await tester.tap(updateButton);
          await tester.pumpAndSettle();

          expect(launcher.launched, [
            Uri.parse(updateConfig.updateDownloadUrl),
          ]);
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final language in ['en', 'ar']) {
      for (final buildNumber in [4, 5]) {
        testWidgets(
          'allows entry when installed build is $buildNumber (>= 4) in $language',
          (tester) async {
            final repo = FakeStartupConfigRepository(activated: updateConfig);
            await pumpDawrApp(
              tester,
              locales: [Locale(language)],
              build: BuildInformation(number: buildNumber),
              startupConfig: repo,
            );

            expect(
              find.byKey(const Key('dawr_welcome_screen')),
              findsOneWidget,
            );
            expect(
              find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
              findsOneWidget,
            );
            expect(
              find.text(language == 'ar' ? 'تحديث التطبيق' : 'Update app'),
              findsNothing,
            );
          },
        );
      }
    }

    testWidgets(
      'disables Update app, hides untrusted URL, and alerts when URL is invalid',
      (tester) async {
        const badUrlConfig = StartupConfig(
          maintenanceEnabled: false,
          maintenanceMessageAr: 'صيانة',
          maintenanceMessageEn: 'Maintenance',
          minSupportedBuildNumber: 4,
          updateDownloadUrl: 'http://insecure.example.com/dawr.apk',
        );
        await pumpDawrApp(
          tester,
          build: const BuildInformation(number: 1),
          startupConfig: FakeStartupConfigRepository(activated: badUrlConfig),
        );

        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Update app'),
        );
        expect(button.onPressed, isNull);
        expect(find.text('Official download link'), findsNothing);
        expect(find.text('http://insecure.example.com/dawr.apk'), findsNothing);
        expect(
          find.text(
            'Download link is unavailable right now. Check again shortly.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'shows alert role on launch failure and clears it on retry success',
      (tester) async {
        final launcher = _RecordingLinkLauncher(result: false);
        await pumpDawrApp(
          tester,
          build: const BuildInformation(number: 1),
          startupConfig: FakeStartupConfigRepository(activated: updateConfig),
          linkLauncher: launcher,
        );

        await tester.tap(find.widgetWithText(FilledButton, 'Update app'));
        await tester.pumpAndSettle();

        const alertText =
            'We couldn’t open the download link. Open it in your browser and try again.';
        expect(find.text(alertText), findsOneWidget);
        final textSemantics = tester
            .getSemantics(find.text(alertText))
            .getSemanticsData();
        expect(textSemantics.flagsCollection.isLiveRegion, isTrue);
        final roleSemantics = tester
            .getSemantics(
              find.byWidgetPredicate(
                (w) =>
                    w is Semantics && w.properties.role == SemanticsRole.alert,
              ),
            )
            .getSemanticsData();
        expect(roleSemantics.role, SemanticsRole.alert);

        launcher.result = true;
        await tester.tap(find.widgetWithText(FilledButton, 'Update app'));
        await tester.pumpAndSettle();
        expect(find.text(alertText), findsNothing);
      },
    );

    testWidgets('reflows cleanly in dark mode, Arabic RTL, and 2x text scale', (
      tester,
    ) async {
      await pumpDawrApp(
        tester,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        build: const BuildInformation(number: 1),
        startupConfig: FakeStartupConfigRepository(activated: updateConfig),
      );

      expect(find.text('مطلوب تحديث التطبيق'), findsOneWidget);
      expect(find.text('تحديث التطبيق'), findsOneWidget);
      expect(find.text('الإصدار المثبّت'), findsOneWidget);
      expect(find.text('الحد الأدنى المطلوب'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.text('مطلوب تحديث التطبيق'))
            .getSemanticsData()
            .flagsCollection
            .isHeader,
        isTrue,
      );
      expect(
        tester
            .getSize(find.widgetWithText(OutlinedButton, 'إعادة التحقق'))
            .height,
        greaterThanOrEqualTo(48),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('offline and fetch failure fallbacks', () {
    for (final language in ['en', 'ar']) {
      testWidgets(
        'allows launch with bundled defaults when offline without cache ($language)',
        (tester) async {
          final repo = FakeStartupConfigRepository(failFetch: true);
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            build: const BuildInformation(number: 1),
            startupConfig: repo,
          );

          expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
          expect(
            find.text(language == 'ar' ? 'الإعدادات' : 'Settings'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'honors cached maintenance config when fetch fails ($language)',
        (tester) async {
          final repo = FakeStartupConfigRepository(
            cached: maintenanceConfig,
            failFetch: true,
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            build: const BuildInformation(number: 1),
            startupConfig: repo,
          );

          expect(
            find.text(
              language == 'ar'
                  ? maintenanceConfig.maintenanceMessageAr
                  : maintenanceConfig.maintenanceMessageEn,
            ),
            findsOneWidget,
          );
          expect(find.byType(Navigator), findsNothing);
        },
      );
      testWidgets(
        'honors cached update-required config when fetch fails ($language)',
        (tester) async {
          final repo = FakeStartupConfigRepository(
            cached: updateConfig,
            failFetch: true,
          );
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            build: const BuildInformation(number: 1),
            startupConfig: repo,
          );

          expect(
            find.text(language == 'ar' ? 'تحديث التطبيق' : 'Update app'),
            findsOneWidget,
          );
          expect(find.byType(Navigator), findsNothing);
        },
      );
    }

    testWidgets(
      'settles Logo B upright when clearing maintenance with animations enabled',
      (tester) async {
        final repo = FakeStartupConfigRepository(activated: maintenanceConfig);
        await pumpDawrApp(
          tester,
          authRepository: PendingAuthRepository(),
          reduceMotion: false,
          settle: false,
          startupConfig: repo,
        );
        // Advance partway through the 600ms launch animation as maintenance blocks.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.text(maintenanceConfig.maintenanceMessageEn),
          findsOneWidget,
        );

        repo.setActivated(StartupConfig.defaults);
        await tester.tap(find.text('Check again'));
        await tester.pumpAndSettle();

        final rotation = tester.widget<RotationTransition>(
          find
              .ancestor(
                of: find.bySemanticsLabel('Dawr logo'),
                matching: find.byType(RotationTransition),
              )
              .first,
        );
        expect(rotation.turns.value, 1.0);
      },
    );

    testWidgets('unexpected repository throw falls back to safe launch', (
      tester,
    ) async {
      await pumpDawrApp(
        tester,
        build: const BuildInformation(number: 1),
        startupConfig: _ThrowingStartupConfigRepository(),
      );

      expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets(
      'rechecks automatically when app resumes from background while blocked',
      (tester) async {
        final repo = FakeStartupConfigRepository(activated: maintenanceConfig);
        await pumpDawrApp(tester, startupConfig: repo);
        expect(
          find.text(maintenanceConfig.maintenanceMessageEn),
          findsOneWidget,
        );

        repo.setActivated(StartupConfig.defaults);
        // The order Android reports, which lifecycle listeners assert.
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
        expect(find.text('Settings'), findsOneWidget);
      },
    );

    testWidgets(
      'disables Check again and shows static Checking label while loading',
      (tester) async {
        final completer = Completer<StartupConfig>();
        await pumpDawrApp(
          tester,
          startupConfig: _CompleterRepo(
            first: maintenanceConfig,
            second: completer.future,
          ),
        );

        await tester.tap(find.text('Check again'));
        await tester.pump();
        expect(find.text('Checking…'), findsOneWidget);
        final button = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Checking…'),
        );
        expect(button.onPressed, isNull);

        completer.complete(maintenanceConfig);
        await tester.pumpAndSettle();
        expect(find.text('Check again'), findsOneWidget);
      },
    );
  });
}

final class _CompleterRepo implements StartupConfigRepository {
  _CompleterRepo({required this.first, required this.second});

  final StartupConfig first;
  final Future<StartupConfig> second;
  var _calls = 0;

  @override
  Future<StartupConfig> fetchStartupConfig() {
    _calls++;
    return _calls == 1 ? Future.value(first) : second;
  }
}
