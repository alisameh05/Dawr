import 'dart:ui' show CheckedState;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12, 0);

  // Load bundled fonts so text metrics and overflow assertions match Android.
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
        final expectedDirection = language == 'ar'
            ? TextDirection.rtl
            : TextDirection.ltr;

        testWidgets('Admin Analytics renders cleanly at $variant', (
          tester,
        ) async {
          final clock = FixedClock(now);
          final backend = FakeBackend(clock: clock);
          addTearDown(backend.close);
          final auth = FakeAuthRepository(
            clock: clock,
            initialUser: AuthUser(
              uid: FakeBackend.primaryAdminUid,
              emailVerified: true,
              lastAuthAt: now,
            ),
            initialProfile: UserAccount(
              uid: FakeBackend.primaryAdminUid,
              role: AccountRole.serviceProvider,
              displayName: 'Admin',
              language: language,
              orgId: FakeBackend.primaryOrgId,
              memberRole: MemberRole.admin,
              assignedQueueIds: const [],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
          );
          addTearDown(auth.dispose);

          await _pumpScopedRoute(
            tester,
            clock: clock,
            backend: backend,
            auth: auth,
            initialLocation: AppRoutes.adminAnalytics,
            language: language,
            brightness: brightness,
            scale: scale.toDouble(),
          );

          final shell = find.byKey(const Key('dawr_admin_shell'));
          expect(shell, findsOneWidget);
          expect(Directionality.of(tester.element(shell)), expectedDirection);
          expect(
            find.text(language == 'ar' ? '٢٠ ديسمبر' : 'December 20'),
            findsOneWidget,
          );
          // All 24 Cairo hours (including zeros) are rendered.
          for (var hour = 0; hour < 24; hour++) {
            final key = 'hourly_bar_${hour.toString().padLeft(2, '0')}';
            expect(find.byKey(Key(key)), findsOneWidget);
          }
          final bar09Semantics = tester
              .getSemantics(find.byKey(const Key('hourly_bar_09')))
              .getSemanticsData();
          expect(
            bar09Semantics.label,
            contains(language == 'ar' ? '٠٩:٠٠' : '09:00'),
          );
          // Today's seeded totals: 5 completed + 1 auto-closed on Certificates
          // and 2 completed on Transcripts = 8 served, 1 missed.
          expect(find.text(language == 'ar' ? '٨' : '8'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('Admin Reviews renders cleanly at $variant', (
          tester,
        ) async {
          final clock = FixedClock(now);
          final backend = FakeBackend(clock: clock);
          addTearDown(backend.close);
          final auth = FakeAuthRepository(
            clock: clock,
            initialUser: AuthUser(
              uid: FakeBackend.primaryAdminUid,
              emailVerified: true,
              lastAuthAt: now,
            ),
            initialProfile: UserAccount(
              uid: FakeBackend.primaryAdminUid,
              role: AccountRole.serviceProvider,
              displayName: 'Admin',
              language: language,
              orgId: FakeBackend.primaryOrgId,
              memberRole: MemberRole.admin,
              assignedQueueIds: const [],
              hasFcmToken: false,
              createdAt: now,
              updatedAt: now,
            ),
          );
          addTearDown(auth.dispose);

          await _pumpScopedRoute(
            tester,
            clock: clock,
            backend: backend,
            auth: auth,
            initialLocation: AppRoutes.adminReviews,
            language: language,
            brightness: brightness,
            scale: scale.toDouble(),
          );

          final shell = find.byKey(const Key('dawr_admin_shell'));
          expect(shell, findsOneWidget);
          expect(Directionality.of(tester.element(shell)), expectedDirection);
          expect(find.text(language == 'ar' ? '٥/٥' : '5/5'), findsWidgets);
          expect(find.text(language == 'ar' ? '٤/٥' : '4/5'), findsWidgets);
          expect(find.text('\u2066A-801\u2069'), findsOneWidget);
          expect(find.textContaining('seed_customer_'), findsNothing);
          expect(find.textContaining('Seed Visitor'), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('Review screen renders cleanly at $variant', (
          tester,
        ) async {
          final clock = FixedClock(now);
          final locale = Locale(language);
          final theme = brightness == Brightness.dark
              ? PaperPassTheme.dark
              : PaperPassTheme.light;
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(390, 884);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          final ticket = Ticket(
            ticketId: 'tkt_appearance_1',
            queueId: FakeBackend.primaryQueueId,
            orgId: FakeBackend.primaryOrgId,
            sessionId: 'ses_appearance',
            orgNameAr: 'شؤون الطلاب - كلية الهندسة',
            orgNameEn: 'Engineering Student Affairs Office',
            queueNameAr: 'شباك الشهادات',
            queueNameEn: 'Certificates Window',
            ticketNumber: 'A-012',
            sequenceNumber: 12,
            isWalkIn: false,
            customerUid: 'cust_appearance',
            displayLabel: 'Nour',
            status: TicketStatus.completed,
            joinedAt: now.subtract(const Duration(minutes: 15)),
            completedAt: now,
            finalizedAt: now,
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                clockProvider.overrideWithValue(clock),
                connectivitySourceProvider.overrideWithValue(
                  const _AlwaysOnline(),
                ),
              ],
              child: MaterialApp(
                theme: PaperPassTypography.localize(theme, locale),
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: MediaQuery(
                  data: MediaQueryData(
                    textScaler: TextScaler.linear(scale.toDouble()),
                  ),
                  child: ReviewScreen(
                    ticketId: ticket.ticketId,
                    initialTicket: ticket,
                    loadTicket: (_) async => ticket,
                    refreshTicket: (_) async => ticket,
                    onReviewed: (_) {},
                    onBack: () {},
                    onBackToHistory: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final screen = find.byKey(const Key('review_screen'));
          expect(screen, findsOneWidget);
          expect(Directionality.of(tester.element(screen)), expectedDirection);
          for (var star = 1; star <= 5; star++) {
            final size = tester.getSize(find.byKey(Key('star_rating_$star')));
            expect(size.width, greaterThanOrEqualTo(48));
            expect(size.height, greaterThanOrEqualTo(48));
          }
          await tester.tap(find.byKey(const Key('star_rating_4')));
          await tester.pumpAndSettle();
          final star4Semantics = tester
              .getSemantics(find.byKey(const Key('star_rating_4')))
              .getSemanticsData();
          expect(
            star4Semantics.flagsCollection.isInMutuallyExclusiveGroup,
            isTrue,
          );
          expect(star4Semantics.flagsCollection.isChecked, CheckedState.isTrue);
          expect(find.text(language == 'ar' ? '٤/٥' : '4/5'), findsOneWidget);
          expect(find.byKey(const Key('review_comment_field')), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}

Future<void> _pumpScopedRoute(
  WidgetTester tester, {
  required FixedClock clock,
  required FakeBackend backend,
  required FakeAuthRepository auth,
  required String initialLocation,
  required String language,
  required Brightness brightness,
  required double scale,
}) async {
  final platform = tester.binding.platformDispatcher;
  platform.localesTestValue = [Locale(language)];
  platform.platformBrightnessTestValue = brightness;
  platform.textScaleFactorTestValue = scale;
  platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 884);
  addTearDown(platform.clearLocalesTestValue);
  addTearDown(platform.clearPlatformBrightnessTestValue);
  addTearDown(platform.clearTextScaleFactorTestValue);
  addTearDown(platform.clearAccessibilityFeaturesTestValue);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clockProvider.overrideWithValue(clock),
        preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        notificationPermissionProvider.overrideWithValue(
          FakeNotificationPermission(),
        ),
        buildInformationProvider.overrideWithValue(
          const BuildInformation(number: 1),
        ),
        fakeBackendProvider.overrideWithValue(backend),
        authRepositoryProvider.overrideWithValue(auth),
        connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
        initialRouteProvider.overrideWithValue(initialLocation),
      ],
      child: _AppearanceRouterApp(brightness: brightness, language: language),
    ),
  );
  await tester.pumpAndSettle();
}

class _AppearanceRouterApp extends ConsumerWidget {
  const _AppearanceRouterApp({
    required this.brightness,
    required this.language,
  });

  final Brightness brightness;
  final String language;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final locale = Locale(language);
    final theme = brightness == Brightness.dark
        ? PaperPassTheme.dark
        : PaperPassTheme.light;
    return MaterialApp.router(
      routerConfig: router,
      theme: PaperPassTypography.localize(theme, locale),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}

final class _AlwaysOnline implements ConnectivitySource {
  const _AlwaysOnline();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}
