import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/data/fake_startup_config_repository.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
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
        testWidgets('Paper Pass launch and buttons renders at $variant', (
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
          expect(find.byType(LaunchScreen), findsOneWidget);
          expect(tester.takeException(), isNull);

          await pushDawrScreen(tester, const _ButtonPreview());
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          expect(find.byType(DawrPrimaryButton), findsOneWidget);
          expect(find.byType(DawrSecondaryButton), findsOneWidget);
          expect(find.byType(DawrDestructiveButton), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('Settings renders at $variant', (tester) async {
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
          expect(find.byType(Scaffold), findsWidgets);
        });

        testWidgets('Maintenance gate renders at $variant', (tester) async {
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
          expect(find.byType(MaintenanceScreen), findsOneWidget);
          expect(find.byType(UpdateRequiredScreen), findsNothing);
        });

        testWidgets('Update required gate renders at $variant', (tester) async {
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
          expect(find.byType(UpdateRequiredScreen), findsOneWidget);
          expect(find.byType(MaintenanceScreen), findsNothing);
        });

        testWidgets('Welcome renders at $variant', (tester) async {
          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            brightness: brightness,
            textScale: scale.toDouble(),
          );
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('dawr_welcome_screen')), findsOneWidget);
        });

        testWidgets('Customer shell renders at $variant', (tester) async {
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
          expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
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
            tester.element(find.byType(CustomerTickets)),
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
          await tester.pumpWidget(const SizedBox.shrink());
        });

        testWidgets('Admin shell renders at $variant', (tester) async {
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
          expect(find.byKey(const Key('dawr_admin_shell')), findsOneWidget);
        });

        testWidgets('Staff shell renders at $variant', (tester) async {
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
          expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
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
