import 'dart:ui' show CheckedState;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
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
          expect(find.text(language == 'ar' ? '٨' : '8'), findsWidgets);
          expect(
            find.byKey(const Key('analytics_compare_section')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('analytics_math_button')),
            findsOneWidget,
          );
          // Single live-region readout on steady-state Analytics screen.
          final liveRegions = find.semantics
              .byPredicate((node) => node.flagsCollection.isLiveRegion)
              .evaluate()
              .toList();
          expect(liveRegions.length, 1);

          // Check labels across the full page in a tall window so off-screen
          // rows are not partially clipped. Verify 48 dp targets on every
          // Analytics control (the 24-bar chart spans 24 equal slices of the
          // phone width; full 48 dp rows live in the "All 24 hours" sheet).
          // True text contrast is checked with solid glyphs in
          // `screen_design_test.dart` (anti-aliased 1x TTF strokes distort
          // pixel-sampled contrast).
          final originalSize = tester.view.physicalSize;
          tester.view.physicalSize = Size(originalSize.width, 4000);
          await tester.pumpAndSettle();
          for (final key in [
            'analytics_range_today',
            'analytics_range_7d',
            'analytics_range_30d',
            'analytics_queue_filter',
            'analytics_math_button',
            'analytics_all_hours_button',
            'analytics_compare_row_${FakeBackend.primaryQueueId}',
            'analytics_compare_row_${FakeBackend.secondaryQueueId}',
          ]) {
            final targetSize = tester.getSize(find.byKey(Key(key)));
            expect(targetSize.width, greaterThanOrEqualTo(48), reason: key);
            expect(targetSize.height, greaterThanOrEqualTo(48), reason: key);
          }
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          tester.view.physicalSize = originalSize;
          await tester.pumpAndSettle();

          // Reduced motion: sheets settle immediately.
          await tester.ensureVisible(
            find.byKey(const Key('analytics_math_button')),
          );
          await tester.tap(find.byKey(const Key('analytics_math_button')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.hasRunningAnimations, isFalse);
          expect(find.byKey(const Key('analytics_math_sheet')), findsOneWidget);
          await tester.tap(
            find.byTooltip(language == 'ar' ? 'إغلاق' : 'Close'),
          );
          await tester.pumpAndSettle();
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
          expect(tester.hasRunningAnimations, isFalse);
          expect(find.byType(BackButton), findsNothing);
          expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);
          expect(find.text(language == 'ar' ? '٥/٥' : '5/5'), findsWidgets);
          expect(find.text(language == 'ar' ? '٤/٥' : '4/5'), findsWidgets);
          expect(find.text('\u2066A-801\u2069'), findsOneWidget);
          expect(
            find.textContaining(language == 'ar' ? '٢٠ ديسمبر' : 'December 20'),
            findsWidgets,
          );
          expect(find.textContaining('seed_customer_'), findsNothing);
          expect(find.textContaining('Seed Visitor'), findsNothing);
          final starIcon = tester.widget<Icon>(
            find
                .descendant(
                  of: find.byKey(const Key('star_rating_1')),
                  matching: find.byType(Icon),
                )
                .first,
          );
          expect(starIcon.color, const Color(0xFFC27803));

          // Zero steady-state live regions on populated Reviews list.
          final steadyLiveRegions = find.semantics
              .byPredicate((node) => node.flagsCollection.isLiveRegion)
              .evaluate()
              .toList();
          expect(steadyLiveRegions, isEmpty);

          // Check 48 dp targets and labeled tap targets across Reviews controls.
          final originalSize = tester.view.physicalSize;
          tester.view.physicalSize = Size(originalSize.width, 4000);
          await tester.pumpAndSettle();
          for (final key in [
            'reviews_queue_filter',
            'reviews_filter_all',
            'reviews_filter_5',
            'reviews_filter_4',
            'reviews_filter_3',
            'reviews_filter_2',
            'reviews_filter_1',
          ]) {
            final targetSize = tester.getSize(find.byKey(Key(key)));
            expect(targetSize.width, greaterThanOrEqualTo(48), reason: key);
            expect(targetSize.height, greaterThanOrEqualTo(48), reason: key);
          }
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          tester.view.physicalSize = originalSize;
          await tester.pumpAndSettle();

          // Reduced motion: Queue picker sheet settles immediately and rows meet 48 dp.
          await tester.tap(find.byKey(const Key('reviews_queue_filter')));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 40));
          expect(tester.hasRunningAnimations, isFalse);
          expect(
            find.byKey(const Key('reviews_queue_picker_sheet')),
            findsOneWidget,
          );
          for (final optionKey in [
            'reviews_queue_option_all',
            'reviews_queue_option_${FakeBackend.primaryQueueId}',
            'reviews_queue_option_${FakeBackend.archivedQueueId}',
          ]) {
            final optionSize = tester.getSize(find.byKey(Key(optionKey)));
            expect(
              optionSize.width,
              greaterThanOrEqualTo(48),
              reason: optionKey,
            );
            expect(
              optionSize.height,
              greaterThanOrEqualTo(48),
              reason: optionKey,
            );
          }
          await tester.tap(
            find.byTooltip(language == 'ar' ? 'إغلاق' : 'Close'),
          );
          await tester.pumpAndSettle();

          // Selecting a filter shows Clear filters (>= 48 dp).
          await tester.tap(find.byKey(const Key('reviews_filter_5')));
          await tester.pumpAndSettle();
          final clearSize = tester.getSize(
            find.byKey(const Key('reviews_clear_filters')),
          );
          expect(clearSize.width, greaterThanOrEqualTo(48));
          expect(clearSize.height, greaterThanOrEqualTo(48));

          // Selecting an archived Queue + 5/5 triggers a single localized no-matches announcement.
          await tester.tap(find.byKey(const Key('reviews_queue_filter')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(
              const Key('reviews_queue_option_${FakeBackend.archivedQueueId}'),
            ),
          );
          await tester.pumpAndSettle();
          final noMatchRegions = find.semantics
              .byPredicate((node) => node.flagsCollection.isLiveRegion)
              .evaluate()
              .toList();
          expect(noMatchRegions.length, 1);
          expect(
            noMatchRegions.single.label,
            language == 'ar'
                ? 'لا توجد تقييمات تطابق هذه الفلاتر.'
                : 'No reviews match these filters.',
          );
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
                ...fakeRepositoryOverrides(),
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
  for (final (label, size, orgNameAr, orgNameEn) in [
    (
      'long_venue_phone',
      const Size(390, 884),
      'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية',
      'Central Office for Student Affairs, International Programs and Institutes',
    ),
    ('single_arabic_venue', const Size(390, 884), 'عيادة النيل التخصصية', null),
    ('single_english_venue', const Size(390, 884), null, 'City Services Desk'),
    (
      'tablet_width',
      const Size(1024, 768),
      'شؤون الطلاب - كلية الهندسة',
      'Engineering Student Affairs Office',
    ),
  ]) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'Admin Analytics handles $label in $language at ${scale}x without overflow',
          (tester) async {
            final clock = FixedClock(now);
            final backend = FakeBackend(clock: clock);
            addTearDown(backend.close);
            final adminCaller = CallerIdentity(
              uid: FakeBackend.primaryAdminUid,
              role: CallerRole.serviceProvider,
              displayName: 'Admin',
              lastAuthAt: now,
            );
            backend.updateOrganization(
              adminCaller,
              orgId: FakeBackend.primaryOrgId,
              nameAr: FieldPatch.set(orgNameAr),
              nameEn: FieldPatch.set(orgNameEn),
            );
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
              brightness: Brightness.light,
              scale: scale,
              viewport: size,
            );

            expect(
              find.byKey(const Key('admin_analytics_screen')),
              findsOneWidget,
            );
            expect(
              find.byKey(const Key('analytics_venue_name')),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );

        for (final brightness in Brightness.values) {
          testWidgets(
            'Admin Reviews handles $label in ${brightness.name} $language at ${scale}x without overflow',
            (tester) async {
              final clock = FixedClock(now);
              final backend = FakeBackend(clock: clock);
              addTearDown(backend.close);
              final adminCaller = CallerIdentity(
                uid: FakeBackend.primaryAdminUid,
                role: CallerRole.serviceProvider,
                displayName: 'Admin',
                lastAuthAt: now,
              );
              backend.updateOrganization(
                adminCaller,
                orgId: FakeBackend.primaryOrgId,
                nameAr: FieldPatch.set(orgNameAr),
                nameEn: FieldPatch.set(orgNameEn),
              );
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
                scale: scale,
                viewport: size,
              );

              expect(
                find.byKey(const Key('admin_reviews_screen')),
                findsOneWidget,
              );
              expect(
                find.byKey(const Key('reviews_venue_name')),
                findsOneWidget,
              );
              expect(find.byType(BackButton), findsNothing);
              expect(tester.takeException(), isNull);
            },
          );
        }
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
  Size viewport = const Size(390, 884),
}) async {
  final platform = tester.binding.platformDispatcher;
  platform.localesTestValue = [Locale(language)];
  platform.platformBrightnessTestValue = brightness;
  platform.textScaleFactorTestValue = scale;
  platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
    disableAnimations: true,
  );
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(platform.clearLocalesTestValue);
  addTearDown(platform.clearPlatformBrightnessTestValue);
  addTearDown(platform.clearTextScaleFactorTestValue);
  addTearDown(platform.clearAccessibilityFeaturesTestValue);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...fakeRepositoryOverrides(includeAuth: false),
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
