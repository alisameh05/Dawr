import 'dart:async';
import 'dart:io';

import 'package:dawr/app.dart';
import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
    await const SvgAssetLoader(GoogleSignInButton.iconAsset).loadBytes(null);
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
            authRepository: PendingAuthRepository(),
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );

          await pushDawrScreen(tester, LaunchScreen(onOpenSettings: () {}));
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

        testWidgets('Welcome at $variant', (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(Scaffold),
            matchesGoldenFile('$references/welcome_$variant.png'),
          );
        });

        testWidgets('Customer shell at $variant', (tester) async {
          final now = DateTime.utc(2026, 12, 20, 12);
          final user = AuthUser(uid: 'c1', lastAuthAt: now);
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
            authRepository: FakeAuthRepository(
              clock: FixedClock(now),
              initialUser: user,
              initialProfile: UserAccount(
                uid: 'c1',
                role: AccountRole.customer,
                displayName: 'Nour',
                language: language,
                orgId: null,
                memberRole: null,
                assignedQueueIds: const [],
                hasFcmToken: false,
                createdAt: now,
                updatedAt: now,
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byKey(const Key('dawr_customer_shell')),
            matchesGoldenFile('$references/customer_shell_$variant.png'),
          );
        });

        testWidgets('Offline and turn banners at $variant', (tester) async {
          final now = DateTime(2026, 12, 20, 12, 34);
          final clock = FixedClock(now);
          final connectivity = StreamController<bool>();
          final auth = FakeAuthRepository(
            clock: clock,
            initialUser: AuthUser(uid: 'c1', lastAuthAt: now),
            initialProfile: UserAccount(
              uid: 'c1',
              role: AccountRole.customer,
              displayName: 'Nour',
              language: language,
              orgId: null,
              memberRole: null,
              assignedQueueIds: const [],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
          );
          addTearDown(auth.dispose);
          addTearDown(connectivity.close);
          connectivity.add(true);
          await pumpDawrApp(
            tester,
            authRepository: auth,
            clock: clock,
            connectivity: _BannerConnectivity(connectivity.stream),
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );
          final backend = ProviderScope.containerOf(
            tester.element(find.byType(TextField)),
          ).read(fakeBackendProvider);
          final ticket = backend.joinQueue(
            'c1',
            'Nour',
            FakeBackend.primaryCode,
          );
          backend.callNext(ticket.queueId);
          await tester.pumpAndSettle();
          connectivity.add(false);
          await tester.pumpAndSettle();
          expect(find.byType(StatusBanner), findsNWidgets(2));
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byType(DawrApp),
            matchesGoldenFile('$references/status_banners_$variant.png'),
          );
          await tester.pumpWidget(const SizedBox.shrink());
        });

        testWidgets('Admin shell at $variant', (tester) async {
          final now = DateTime.utc(2026, 12, 20, 12);
          final user = AuthUser(uid: 'a1', lastAuthAt: now);
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
            authRepository: FakeAuthRepository(
              clock: FixedClock(now),
              initialUser: user,
              initialProfile: UserAccount(
                uid: 'a1',
                role: AccountRole.serviceProvider,
                displayName: 'Admin',
                language: language,
                orgId: 'org_1',
                memberRole: MemberRole.admin,
                assignedQueueIds: const [],
                hasFcmToken: false,
                createdAt: now,
                updatedAt: now,
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byKey(const Key('dawr_admin_shell')),
            matchesGoldenFile('$references/admin_shell_$variant.png'),
          );
        });

        testWidgets('Staff shell at $variant', (tester) async {
          final now = DateTime.utc(2026, 12, 20, 12);
          final user = AuthUser(uid: 's1', lastAuthAt: now);
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
            authRepository: FakeAuthRepository(
              clock: FixedClock(now),
              initialUser: user,
              initialProfile: UserAccount(
                uid: 's1',
                role: AccountRole.serviceProvider,
                displayName: 'Staff',
                language: language,
                orgId: 'org_1',
                memberRole: MemberRole.staff,
                assignedQueueIds: const ['q_reception', 'q_lab'],
                hasFcmToken: false,
                createdAt: now,
                updatedAt: now,
              ),
            ),
          );
          expect(tester.takeException(), isNull);
          await expectLater(
            find.byKey(const Key('dawr_staff_shell')),
            matchesGoldenFile('$references/staff_shell_$variant.png'),
          );
        });
      }
    }
  }
}

class _BannerConnectivity implements ConnectivitySource {
  const _BannerConnectivity(this.stream);

  final Stream<bool> stream;

  @override
  Stream<bool> watchOnline() => stream;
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
