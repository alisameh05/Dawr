import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/dev/fake_repository_overrides.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/fake_device_permissions.dart';
import 'support/ticket_harness.dart';

void main() {
  final baseNow = DateTime.utc(2026, 12, 20, 10, 0);

  AuthUser makeUser(String uid) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    lastAuthAt: baseNow,
  );

  UserAccount makeProfile({
    required String uid,
    required AccountRole role,
    required String language,
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds = const [],
  }) => UserAccount(
    uid: uid,
    role: role,
    displayName: 'Test $uid',
    language: language,
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: baseNow,
    updatedAt: baseNow,
  );

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Customer submits editable review respecting canMutate; Admin sees live Analytics and Reviews ($language)',
      (tester) async {
        final clock = FixedClock(baseNow);
        final backend = FakeBackend(clock: clock);
        addTearDown(backend.close);

        const customerUid = 'cust_seam_1';
        final customerAuth = FakeAuthRepository(
          clock: clock,
          initialUser: makeUser(customerUid),
          initialProfile: makeProfile(
            uid: customerUid,
            role: AccountRole.customer,
            language: language,
          ),
        );
        addTearDown(customerAuth.dispose);

        final connectivity = _TestConnectivity();
        addTearDown(connectivity.close);

        final platform = tester.binding.platformDispatcher;
        platform.localesTestValue = [Locale(language)];
        platform.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 884);
        addTearDown(platform.clearLocalesTestValue);
        addTearDown(platform.clearAccessibilityFeaturesTestValue);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('customer_scope'),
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
              authRepositoryProvider.overrideWithValue(customerAuth),
              connectivitySourceProvider.overrideWithValue(connectivity),
              chimePlayerProvider.overrideWithValue(const _SilentChime()),
            ],
            child: _LocalizedTestApp(language: language),
          ),
        );
        await tester.pumpAndSettle();

        final m = AppLocalizations.of(
          tester.element(find.byKey(const Key('dawr_customer_shell'))),
        )!;

        // Customer joins queue and Staff serves & completes the ticket.
        final ticket = backend.joinQueue(
          customerUid,
          'Nour',
          FakeBackend.primaryCode,
        );
        await tester.pumpAndSettle();
        backend.callNext(FakeBackend.primaryQueueId);
        await tester.pumpAndSettle();
        clock.time = clock.time.add(const Duration(minutes: 1));
        backend.startServing(FakeBackend.primaryQueueId);
        await tester.pumpAndSettle();
        clock.time = clock.time.add(const Duration(minutes: 3));
        backend.complete(FakeBackend.primaryQueueId);
        await tester.pumpAndSettle();
        await scrollAndTap(tester, outcomeCard(ticket));
        await scrollAndTap(
          tester,
          find.byKey(const Key('leave_private_review_button')),
        );

        // Go offline: review screen locks through offlineGuardProvider.
        connectivity.online = false;
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('review_screen')), findsOneWidget);
        expect(find.text(m.reviewOfflineDisabled), findsOneWidget);
        final star1Size = tester.getSize(
          find.byKey(const Key('star_rating_1')),
        );
        expect(star1Size.width, greaterThanOrEqualTo(48));
        expect(star1Size.height, greaterThanOrEqualTo(48));
        await tester.ensureVisible(find.byKey(const Key('star_rating_3')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('star_rating_3')));
        await tester.pumpAndSettle();
        expect(find.text(language == 'ar' ? '٠/٥' : '0/5'), findsOneWidget);
        final submitFinder = find.widgetWithText(
          FilledButton,
          m.reviewSubmitAction,
        );
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

        final reviewsBeforeReconnect = backend
            .listOrganizationReviews(
              FakeBackend.primaryAdminUid,
              orgId: FakeBackend.primaryOrgId,
              pageSize: ReviewContractLimits.defaultPageSize,
            )
            .items
            .length;
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        // Reconnect: offlineGuardProvider unlocks. Nothing was queued or replayed.
        connectivity.online = true;
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNotNull);
        expect(
          backend
              .listOrganizationReviews(
                FakeBackend.primaryAdminUid,
                orgId: FakeBackend.primaryOrgId,
                pageSize: ReviewContractLimits.defaultPageSize,
              )
              .items
              .length,
          reviewsBeforeReconnect,
        );

        // Select 3 stars, then edit to 5 stars before submission.
        await tester.tap(find.byKey(const Key('star_rating_3')));
        await tester.pumpAndSettle();
        expect(find.text(language == 'ar' ? '٣/٥' : '3/5'), findsOneWidget);

        await tester.tap(find.byKey(const Key('star_rating_5')));
        await tester.pumpAndSettle();
        expect(find.text(language == 'ar' ? '٥/٥' : '5/5'), findsOneWidget);

        const reviewComment = 'Fast counter service today!';
        await tester.enterText(
          find.byKey(const Key('review_comment_field')),
          reviewComment,
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('review_submitted_confirmation')),
          findsOneWidget,
        );
        expect(find.text(m.reviewSubmitAction), findsNothing);
        // Check star color token matches DESIGN.md (#C27803), not #FFB400.
        final starIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('star_rating_5')),
            matching: find.byType(Icon),
          ),
        );
        expect(starIcon.color, const Color(0xFFC27803));

        // Switch to Org Admin on the same shared FakeBackend.
        final adminAuth = FakeAuthRepository(
          clock: clock,
          initialUser: makeUser(FakeBackend.primaryAdminUid),
          initialProfile: makeProfile(
            uid: FakeBackend.primaryAdminUid,
            role: AccountRole.serviceProvider,
            language: language,
            orgId: FakeBackend.primaryOrgId,
            memberRole: MemberRole.admin,
          ),
        );
        addTearDown(adminAuth.dispose);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('admin_scope'),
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
              authRepositoryProvider.overrideWithValue(adminAuth),
              connectivitySourceProvider.overrideWithValue(
                const _AlwaysOnline(),
              ),
              initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
            ],
            child: _LocalizedTestApp(language: language),
          ),
        );
        await tester.pumpAndSettle();

        // Analytics tab shows Cairo date and derived counts (8 seeded + 1 new served = 9 -> totalServed = 7 on today).
        expect(find.byKey(const Key('analytics_date_range')), findsOneWidget);
        expect(
          find.text(language == 'ar' ? '٢٠ ديسمبر' : 'December 20'),
          findsOneWidget,
        );
        // Tap zero-count hour 03 and non-zero hour 12.
        await tester.ensureVisible(find.byKey(const Key('hourly_bar_03')));
        await tester.tap(find.byKey(const Key('hourly_bar_03')));
        await tester.pumpAndSettle();
        expect(
          find.text(language == 'ar' ? '٠٣:٠٠ — ٠ تذكرة' : '03:00 — 0 served'),
          findsOneWidget,
        );

        await scrollAndTap(tester, find.byKey(const Key('analytics_range_7d')));
        expect(
          find.text(
            language == 'ar'
                ? '١٤ ديسمبر – ٢٠ ديسمبر'
                : 'December 14 – December 20',
          ),
          findsOneWidget,
        );

        // Open Reviews tab and verify the newly submitted review appears without Customer PII.
        await tester.tap(find.byKey(const Key('dawr_nav_tab_3')));
        await tester.pumpAndSettle();
        expect(find.text(reviewComment), findsOneWidget);
        expect(find.text('\u2066${ticket.ticketNumber}\u2069'), findsOneWidget);
        expect(find.textContaining('cust_seam_1'), findsNothing);
        expect(find.textContaining('Nour'), findsNothing);
        expect(find.textContaining('@example.com'), findsNothing);

        // Filter to 4 stars -> hides the 5-star review, keeps the seeded 4-star review.
        await tester.tap(find.byKey(const Key('reviews_filter_4')));
        await tester.pumpAndSettle();
        expect(find.text(reviewComment), findsNothing);
        expect(
          find.text('Clear waiting updates and friendly desk staff.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Admin Analytics and Reviews show inline retry on error and distinct empty state',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      final errorStats = _FailingOnceAnalyticsRepository(
        FakeBackend(clock: clock, seedHistory: false),
      );
      final errorReviews = _FailingOnceReviewRepository(
        FakeBackend(clock: clock, seedHistory: false),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeAnalytics: false,
              includeReview: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            analyticsRepositoryProvider.overrideWithValue(errorStats),
            reviewRepositoryProvider.overrideWithValue(errorReviews),
            initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // Error state keeps date filters visible and does NOT show empty state.
      final semantics = tester.ensureSemantics();
      expect(find.byKey(const Key('analytics_range_today')), findsOneWidget);
      expect(find.byKey(const Key('analytics_empty')), findsNothing);
      const errorMessage =
          'The service is temporarily unavailable. Check your connection and try again shortly.';
      expect(find.text(errorMessage), findsOneWidget);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        [errorMessage],
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('analytics_empty')), findsOneWidget);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        ['No completed activity in this period yet.'],
      );
      semantics.dispose();

      // Reviews error -> inline retry -> distinct empty state.
      await tester.tap(find.byKey(const Key('dawr_nav_tab_3')));
      await tester.pumpAndSettle();
      final reviewSemantics = tester.ensureSemantics();
      expect(find.byKey(const Key('reviews_queue_filter')), findsOneWidget);
      expect(find.byKey(const Key('reviews_filter_all')), findsOneWidget);
      expect(find.byKey(const Key('reviews_empty')), findsNothing);
      expect(find.byKey(const Key('reviews_no_matches')), findsNothing);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        [errorMessage],
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviews_empty')), findsOneWidget);
      expect(find.byKey(const Key('reviews_no_matches')), findsNothing);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        ['No reviews yet.'],
      );
      reviewSemantics.dispose();
    },
  );

  testWidgets('Staff cannot reach Admin Analytics or Reviews screens', (
    tester,
  ) async {
    final clock = FixedClock(baseNow);
    final backend = FakeBackend(clock: clock);
    addTearDown(backend.close);

    final staffAuth = FakeAuthRepository(
      clock: clock,
      initialUser: makeUser('staff_1'),
      initialProfile: makeProfile(
        uid: 'staff_1',
        role: AccountRole.serviceProvider,
        language: 'en',
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      ),
    );
    addTearDown(staffAuth.dispose);

    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: staffAuth,
      initialLocation: AppRoutes.adminReviews,
    );
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    expect(find.byKey(const Key('dawr_admin_shell')), findsNothing);
  });

  testWidgets(
    'Full Analytics: ranges, archived queue filter, peak tie, How calculated, All 24 hours, and Compare Queues',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);

      // Add a third active queue with no activity so Compare Queues includes it.
      final adminCaller = CallerIdentity(
        uid: FakeBackend.primaryAdminUid,
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        lastAuthAt: baseNow,
      );
      final idleQueue = backend.createQueue(
        adminCaller,
        requestId: '00000000-0000-4000-8000-000000009901',
        orgId: FakeBackend.primaryOrgId,
        nameAr: 'شباك هادئ',
        nameEn: 'Quiet Desk',
        prefix: 'Q',
      );
      final spyStats = _SpyAnalyticsRepository(backend);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeAnalytics: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            analyticsRepositoryProvider.overrideWithValue(spyStats),
            initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // Compare Queues used exactly ONE all-Queues read.
      expect(spyStats.calls.length, 1);
      expect(spyStats.calls.single.queueId, isNull);

      // Hero shows served split and all KPIs.
      expect(find.text('7 completed · 1 auto-closed'), findsOneWidget);
      expect(find.byKey(const Key('analytics_kpi_avg_wait')), findsOneWidget);
      expect(
        find.byKey(const Key('analytics_kpi_avg_service')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('analytics_kpi_completion_rate')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('analytics_kpi_missed')), findsOneWidget);
      expect(find.byKey(const Key('analytics_kpi_canceled')), findsOneWidget);

      // Compare Queues includes active queues with no activity and raw-sum total.
      expect(
        find.byKey(const Key('analytics_compare_section')),
        findsOneWidget,
      );
      expect(
        find.byKey(Key('analytics_compare_row_${idleQueue.queueId}')),
        findsOneWidget,
      );
      expect(find.text('No activity in this period'), findsOneWidget);
      expect(find.byKey(const Key('analytics_compare_total')), findsOneWidget);

      // How calculated sheet explains metrics using values on screen.
      await scrollAndTap(
        tester,
        find.byKey(const Key('analytics_math_button')),
      );
      expect(find.byKey(const Key('analytics_math_sheet')), findsOneWidget);
      expect(
        find.text('7 completed + 1 auto-closed = 8 served.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Tapping a Compare Queues row applies that Queue filter (Certificates Window).
      await scrollAndTap(
        tester,
        find.byKey(
          const Key('analytics_compare_row_${FakeBackend.primaryQueueId}'),
        ),
      );
      expect(spyStats.calls.last.queueId, FakeBackend.primaryQueueId);
      expect(find.byKey(const Key('analytics_compare_section')), findsNothing);

      // Certificates today ties at 09:00 (2) and 10:00 (2) -> earliest hour 09:00 wins!
      expect(find.text('Peak hour: 09:00 (2 served)'), findsOneWidget);
      await scrollAndTap(
        tester,
        find.byKey(const Key('analytics_all_hours_button')),
      );
      expect(
        find.byKey(const Key('analytics_all_hours_sheet')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics_hour_row_09')),
          matching: find.text('Peak'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics_hour_row_10')),
          matching: find.text('Peak'),
        ),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      // Switch to archived Queue via Queue picker -> marked History only, empty today.
      await scrollAndTap(
        tester,
        find.byKey(const Key('analytics_queue_filter')),
      );
      expect(
        find.byKey(const Key('analytics_queue_picker_sheet')),
        findsOneWidget,
      );
      expect(find.text('History only'), findsWidgets);
      final semantics = tester.ensureSemantics();
      await scrollAndTap(
        tester,
        find.byKey(
          const Key('analytics_queue_option_${FakeBackend.archivedQueueId}'),
        ),
      );
      expect(
        find.byKey(const Key('analytics_archived_banner')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('analytics_empty')), findsOneWidget);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        ['No completed activity in this period yet.'],
      );
      semantics.dispose();

      // Switch to Last 7 days -> archived history appears and filter stays set.
      await scrollAndTap(tester, find.byKey(const Key('analytics_range_7d')));
      expect(find.byKey(const Key('analytics_empty')), findsNothing);
      expect(find.text('1 completed · 1 auto-closed'), findsOneWidget);

      // Last 30 days keeps the selected Queue filter and widens the date range.
      await scrollAndTap(tester, find.byKey(const Key('analytics_range_30d')));
      expect(find.text('November 21 – December 20'), findsOneWidget);
      expect(
        find.byKey(const Key('analytics_archived_banner')),
        findsOneWidget,
      );

      // Return to All queues and verify Compare Queues includes archived queue with activity.
      await scrollAndTap(
        tester,
        find.byKey(const Key('analytics_view_all_queues')),
      );
      expect(
        find.byKey(
          const Key('analytics_compare_row_${FakeBackend.archivedQueueId}'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Only auto-closed visits show Unavailable (never 0% or NaN) and Cairo day updates on resume',
    (tester) async {
      final clock = FixedClock(baseNow);
      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final autoClosedOnly = _FixedStatsAnalyticsRepository([
        DailyQueueStats(
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          dateCairo: '2026-12-20',
          completedCount: 0,
          autoClosedCount: 2,
          missedCount: 0,
          canceledCount: 0,
          totalWaitSeconds: 600,
          waitSampleCount: 2,
          totalValidServiceSeconds: 0,
          validServiceSampleCount: 0,
          hourlyCounts: const {'10': 2},
          updatedAt: baseNow,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeAnalytics: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            analyticsRepositoryProvider.overrideWithValue(autoClosedOnly),
            initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 completed · 2 auto-closed'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics_kpi_avg_service')),
          matching: find.text('Unavailable'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics_kpi_completion_rate')),
          matching: find.text('Unavailable'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('analytics_kpi_missed')),
          matching: find.text('0 (Unavailable)'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('NaN'), findsNothing);
      expect(find.textContaining('0%'), findsNothing);

      // Advance clock across Cairo midnight and resume app.
      clock.time = DateTime.utc(2026, 12, 20, 22, 30); // 2026-12-21 00:30 Cairo
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('December 21'), findsOneWidget);
      expect(autoClosedOnly.lastStartDateCairo, '2026-12-21');
      expect(autoClosedOnly.lastEndDateCairo, '2026-12-21');

      // Advance clock across another Cairo midnight WITHOUT lifecycle event;
      // changing the range still picks up the new Cairo date.
      clock.time = DateTime.utc(2026, 12, 21, 22, 30); // 2026-12-22 00:30 Cairo
      await scrollAndTap(tester, find.byKey(const Key('analytics_range_7d')));
      expect(find.text('December 16 – December 22'), findsOneWidget);
      expect(autoClosedOnly.lastStartDateCairo, '2026-12-16');
      expect(autoClosedOnly.lastEndDateCairo, '2026-12-22');
    },
  );

  testWidgets(
    'Queue filter and compare rows expose semantic tap actions and activate',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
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
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      final filterFinder = find.byKey(const Key('analytics_queue_filter'));
      expect(
        tester.getSemantics(filterFinder),
        matchesSemantics(
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      tester.semantics.tap(
        find.semantics.byPredicate((node) => node.label == 'Queue: All queues'),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('analytics_queue_picker_sheet')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      final rowFinder = find.byKey(
        const Key('analytics_compare_row_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(rowFinder),
        matchesSemantics(isButton: true, hasTapAction: true),
      );
      tester.semantics.tap(
        find.semantics.byPredicate(
          (node) => node.label.startsWith('Certificates Window,'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('analytics_compare_section')), findsNothing);
      expect(find.text('Certificates Window'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets(
    'Queue list failure shows retry, hides comparison until loaded, and recovers',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      final failingOnceOrg = _FailingOnceOrgRepository(backend);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWithValue(failingOnceOrg),
            initialRouteProvider.overrideWithValue(AppRoutes.adminAnalytics),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // Stats succeed, queue list failed -> retry visible, filter disabled,
      // comparison hidden (no unnamed rows). Error note is announced.
      final semantics = tester.ensureSemantics();
      expect(
        find.byKey(const Key('analytics_queue_list_error')),
        findsOneWidget,
      );
      expect(
        find.semantics
            .byPredicate(
              (node) =>
                  node.flagsCollection.isLiveRegion &&
                  node.label.contains("Couldn't load the queue list."),
            )
            .evaluate(),
        hasLength(1),
      );
      semantics.dispose();
      expect(
        find.byKey(const Key('analytics_queue_list_retry')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('analytics_compare_section')), findsNothing);
      expect(find.byKey(const Key('analytics_hero')), findsOneWidget);

      await scrollAndTap(
        tester,
        find.byKey(const Key('analytics_queue_list_retry')),
      );
      await scrollAndTap(tester, find.byKey(const Key('analytics_range_7d')));

      expect(find.byKey(const Key('analytics_queue_list_error')), findsNothing);
      expect(
        find.byKey(const Key('analytics_compare_section')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(
            const Key('analytics_compare_row_${FakeBackend.archivedQueueId}'),
          ),
          matching: find.text('Legacy Desk'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(
            const Key('analytics_compare_row_${FakeBackend.archivedQueueId}'),
          ),
          matching: find.text('History only'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Full Reviews: combined Queue and rating filters, Clear filters, archived Queue name, and distinct empty states',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final spyReviews = _SpyReviewRepository(backend);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeReview: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            reviewRepositoryProvider.overrideWithValue(spyReviews),
            initialRouteProvider.overrideWithValue(AppRoutes.adminReviews),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // Reviews stays a tab with no back arrow.
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('dawr_bottom_nav')), findsOneWidget);
      expect(find.byKey(const Key('dawr_nav_marker_3')), findsOneWidget);

      // Star color uses DESIGN.md star token (#C27803).
      final firstStar = tester.widget<Icon>(
        find
            .descendant(
              of: find.byKey(const Key('star_rating_1')),
              matching: find.byType(Icon),
            )
            .first,
      );
      expect(firstStar.color, const Color(0xFFC27803));

      // All 7 seeded reviews render including archived Queue name & badge,
      // date + Cairo time, and zero Customer identity.
      expect(find.text('Legacy Desk'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
      expect(find.text('Certificates Window'), findsWidgets);
      expect(find.text('Transcripts Window'), findsWidgets);
      expect(find.textContaining('December 20, 2026 ·'), findsWidgets);
      expect(find.textContaining('seed_customer_'), findsNothing);
      expect(find.textContaining('Seed Visitor'), findsNothing);
      expect(find.textContaining('@example.com'), findsNothing);
      expect(find.byKey(const Key('reviews_clear_filters')), findsNothing);
      expect(spyReviews.calls.last.pageSize, 20);
      expect(spyReviews.calls.last.hasCursor, isFalse);

      // Combine Queue filter (Transcripts Window) + rating filter (5/5).
      await scrollAndTap(tester, find.byKey(const Key('reviews_queue_filter')));
      expect(
        find.byKey(const Key('reviews_queue_picker_sheet')),
        findsOneWidget,
      );
      await scrollAndTap(
        tester,
        find.byKey(
          const Key('reviews_queue_option_${FakeBackend.secondaryQueueId}'),
        ),
      );
      expect(find.byKey(const Key('reviews_clear_filters')), findsOneWidget);
      expect(spyReviews.calls.last.queueId, FakeBackend.secondaryQueueId);
      expect(spyReviews.calls.last.rating, isNull);
      expect(spyReviews.calls.last.hasCursor, isFalse);

      await scrollAndTap(tester, find.byKey(const Key('reviews_filter_5')));
      expect(spyReviews.calls.last.queueId, FakeBackend.secondaryQueueId);
      expect(spyReviews.calls.last.rating, 5);
      expect(spyReviews.calls.last.hasCursor, isFalse);
      expect(
        find.text('Smooth transcript pickup with zero hassle.'),
        findsOneWidget,
      );
      expect(find.text('خدمة سريعة ومنظمة جدًا عند الشباك.'), findsNothing);

      // Switch rating to 4/5 with Transcripts still selected -> distinct no-matches state.
      final semantics = tester.ensureSemantics();
      await scrollAndTap(tester, find.byKey(const Key('reviews_filter_4')));
      expect(find.byKey(const Key('reviews_no_matches')), findsOneWidget);
      expect(find.byKey(const Key('reviews_empty')), findsNothing);
      expect(find.text('No reviews match these filters.'), findsOneWidget);
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        ['No reviews match these filters.'],
      );
      semantics.dispose();

      // Clear filters from the empty state resets both filters to page 1.
      final emptyClearSize = tester.getSize(
        find.byKey(const Key('reviews_empty_clear_filters')),
      );
      expect(emptyClearSize.width, greaterThanOrEqualTo(48));
      expect(emptyClearSize.height, greaterThanOrEqualTo(48));
      await scrollAndTap(
        tester,
        find.byKey(const Key('reviews_empty_clear_filters')),
      );
      expect(spyReviews.calls.last.queueId, isNull);
      expect(spyReviews.calls.last.rating, isNull);
      expect(spyReviews.calls.last.hasCursor, isFalse);
      expect(find.byKey(const Key('reviews_clear_filters')), findsNothing);
      expect(find.text('خدمة سريعة ومنظمة جدًا عند الشباك.'), findsOneWidget);

      // Filter to archived Queue and confirm its review & name stay intact.
      await scrollAndTap(tester, find.byKey(const Key('reviews_queue_filter')));
      expect(
        find.descendant(
          of: find.byKey(const Key('reviews_queue_picker_sheet')),
          matching: find.text('Archived'),
        ),
        findsWidgets,
      );
      await scrollAndTap(
        tester,
        find.byKey(
          const Key('reviews_queue_option_${FakeBackend.archivedQueueId}'),
        ),
      );
      expect(find.text('تجربة جيدة قبل إغلاق هذا الشباك.'), findsOneWidget);
      expect(find.text('Legacy Desk'), findsWidgets);
      expect(find.text('Archived'), findsWidgets);

      // Top Clear filters button meets 48 dp target and resets again.
      final clearSize = tester.getSize(
        find.byKey(const Key('reviews_clear_filters')),
      );
      expect(clearSize.width, greaterThanOrEqualTo(48));
      expect(clearSize.height, greaterThanOrEqualTo(48));
      await scrollAndTap(
        tester,
        find.byKey(const Key('reviews_clear_filters')),
      );
      expect(find.byKey(const Key('reviews_clear_filters')), findsNothing);
      expect(
        find.text('Smooth transcript pickup with zero hassle.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Full Reviews: 20-item pages newest first, failed next page keeps loaded reviews with retry, and filter restarts from page 1',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);

      // Create 25 real reviews via the shared backend, newest last.
      for (var i = 1; i <= 25; i++) {
        final cust = 'cust_page_$i';
        final ticket = backend.joinQueue(
          cust,
          'Visitor $i',
          FakeBackend.primaryCode,
        );
        backend.callNext(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 30));
        backend.startServing(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 30));
        backend.complete(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 10));
        backend.submitReview(
          cust,
          ticketId: ticket.ticketId,
          rating: i.isEven ? 5 : 4,
          comment: 'Review #$i',
        );
      }

      final pagedReviews = _FailOnceNextPageReviewRepository(backend);
      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeReview: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            reviewRepositoryProvider.overrideWithValue(pagedReviews),
            initialRouteProvider.overrideWithValue(AppRoutes.adminReviews),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // First page: 20 items, newest first (#25 down to #6), #5 not loaded yet.
      expect(pagedReviews.calls.length, 1);
      expect(pagedReviews.calls.first.pageSize, 20);
      expect(pagedReviews.calls.first.hasCursor, isFalse);
      expect(find.text('Review #25'), findsOneWidget);
      expect(find.text('Review #6'), findsOneWidget);
      expect(find.text('Review #5'), findsNothing);
      expect(find.textContaining('cust_page_'), findsNothing);
      expect(find.textContaining('Visitor '), findsNothing);

      // Verify newest-first ordering visually.
      final y25 = tester.getTopLeft(find.text('Review #25')).dy;
      final y24 = tester.getTopLeft(find.text('Review #24')).dy;
      expect(y25, lessThan(y24));

      // Trigger next page -> fails once, keeps all 20 loaded reviews & shows retry.
      final semantics = tester.ensureSemantics();
      await tester.ensureVisible(find.byKey(const Key('reviews_load_more')));
      await tester.pumpAndSettle();
      final loadMoreSize = tester.getSize(
        find.byKey(const Key('reviews_load_more')),
      );
      expect(loadMoreSize.width, greaterThanOrEqualTo(48));
      expect(loadMoreSize.height, greaterThanOrEqualTo(48));
      await tester.tap(find.byKey(const Key('reviews_load_more')));
      await tester.pumpAndSettle();
      expect(find.text('Review #25'), findsOneWidget);
      expect(find.text('Review #6'), findsOneWidget);
      expect(find.text('Review #5'), findsNothing);
      expect(find.byKey(const Key('reviews_load_more_error')), findsOneWidget);
      expect(find.byKey(const Key('reviews_load_more_retry')), findsOneWidget);
      final retrySize = tester.getSize(
        find.byKey(const Key('reviews_load_more_retry')),
      );
      expect(retrySize.width, greaterThanOrEqualTo(48));
      expect(retrySize.height, greaterThanOrEqualTo(48));
      expect(find.byKey(const Key('reviews_load_more')), findsNothing);
      const errorMessage =
          'The service is temporarily unavailable. Check your connection and try again shortly.';
      expect(
        [
          for (final node
              in find.semantics
                  .byPredicate((node) => node.flagsCollection.isLiveRegion)
                  .evaluate())
            node.label,
        ],
        [errorMessage],
      );
      semantics.dispose();

      // Retry next page -> appends remaining 5 reviews (#5 down to #1).
      await scrollAndTap(
        tester,
        find.byKey(const Key('reviews_load_more_retry')),
      );
      expect(pagedReviews.calls.last.pageSize, 20);
      expect(pagedReviews.calls.last.hasCursor, isTrue);
      expect(find.byKey(const Key('reviews_load_more_error')), findsNothing);
      expect(find.byKey(const Key('reviews_load_more')), findsNothing);
      expect(find.text('Review #25'), findsOneWidget);
      expect(find.text('Review #5'), findsOneWidget);
      expect(find.text('Review #1'), findsOneWidget);

      // Changing a filter starts again from page 1.
      final scrollFinder = find.byKey(const Key('admin_reviews_scroll'));
      await tester.drag(scrollFinder, const Offset(0, 5000));
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.byKey(const Key('reviews_filter_5')));
      expect(pagedReviews.calls.last.rating, 5);
      expect(pagedReviews.calls.last.pageSize, 20);
      expect(pagedReviews.calls.last.hasCursor, isFalse);
      expect(find.text('Review #24'), findsOneWidget);
      expect(find.text('Review #25'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Full Reviews: long comments collapse with Show more while TalkBack receives full text',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);

      const longComment =
          'The counter staff answered every question carefully, checked all of my stamped transcripts twice, and explained the follow-up window clearly so I knew exactly when to return next week without waiting in line again. Thank you for the calm and organized desk experience.';
      final ticket = backend.joinQueue(
        'cust_long_1',
        'Long Comment Visitor',
        FakeBackend.primaryCode,
      );
      backend.callNext(FakeBackend.primaryQueueId);
      clock.time = clock.time.add(const Duration(seconds: 30));
      backend.startServing(FakeBackend.primaryQueueId);
      clock.time = clock.time.add(const Duration(seconds: 30));
      backend.complete(FakeBackend.primaryQueueId);
      clock.time = clock.time.add(const Duration(seconds: 10));
      final review = backend.submitReview(
        'cust_long_1',
        ticketId: ticket.ticketId,
        rating: 5,
        comment: longComment,
      );

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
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
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            initialRouteProvider.overrideWithValue(AppRoutes.adminReviews),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      final semantics = tester.ensureSemantics();
      final commentFinder = find.byKey(
        Key('review_comment_${review.reviewId}'),
      );
      final expandFinder = find.byKey(Key('review_expand_${review.reviewId}'));

      // Visually collapsed to 3 lines, yet TalkBack receives the FULL text.
      expect(tester.widget<Text>(commentFinder).maxLines, 3);
      expect(tester.getSemantics(commentFinder).label, longComment);
      expect(
        find.descendant(of: expandFinder, matching: find.text('Show more')),
        findsOneWidget,
      );
      expect(tester.getSize(expandFinder).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(expandFinder).width, greaterThanOrEqualTo(48));

      // Expand to full comment.
      await scrollAndTap(tester, expandFinder);
      expect(tester.widget<Text>(commentFinder).maxLines, isNull);
      expect(
        find.descendant(of: expandFinder, matching: find.text('Show less')),
        findsOneWidget,
      );

      // Collapse again.
      await scrollAndTap(tester, expandFinder);
      expect(tester.widget<Text>(commentFinder).maxLines, 3);
      expect(tester.getSemantics(commentFinder).label, longComment);
      semantics.dispose();
    },
  );

  testWidgets(
    'Full Reviews: queue list failure shows inline retry, keeps reviews readable, and recovers',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final failingOnceOrg = _FailingOnceOrgRepository(backend);

      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeOrganization: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            organizationRepositoryProvider.overrideWithValue(failingOnceOrg),
            initialRouteProvider.overrideWithValue(AppRoutes.adminReviews),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      final semantics = tester.ensureSemantics();
      expect(find.byKey(const Key('reviews_queue_list_error')), findsOneWidget);
      expect(
        find.semantics
            .byPredicate(
              (node) =>
                  node.flagsCollection.isLiveRegion &&
                  node.label.contains("Couldn't load queue names."),
            )
            .evaluate(),
        hasLength(1),
      );
      semantics.dispose();

      // Reviews still render with fallback queue name.
      expect(find.text('خدمة سريعة ومنظمة جدًا عند الشباك.'), findsOneWidget);

      final queueRetrySize = tester.getSize(
        find.byKey(const Key('reviews_queue_list_retry')),
      );
      expect(queueRetrySize.width, greaterThanOrEqualTo(48));
      expect(queueRetrySize.height, greaterThanOrEqualTo(48));
      await scrollAndTap(
        tester,
        find.byKey(const Key('reviews_queue_list_retry')),
      );
      expect(find.byKey(const Key('reviews_queue_list_error')), findsNothing);
      expect(find.text('Legacy Desk'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
    },
  );

  testWidgets(
    'Full Reviews: stale in-flight next-page response after filter change is ignored',
    (tester) async {
      final clock = FixedClock(baseNow);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);

      for (var i = 1; i <= 21; i++) {
        final cust = 'cust_race_$i';
        final ticket = backend.joinQueue(
          cust,
          'Race $i',
          FakeBackend.primaryCode,
        );
        backend.callNext(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 30));
        backend.startServing(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 30));
        backend.complete(FakeBackend.primaryQueueId);
        clock.time = clock.time.add(const Duration(seconds: 10));
        backend.submitReview(
          cust,
          ticketId: ticket.ticketId,
          rating: i == 1 ? 1 : 5,
          comment: 'Race #$i',
        );
      }

      final completer = Completer<ReviewPage>();
      final raceRepo = _DelayedNextPageReviewRepository(backend, completer);
      final adminAuth = FakeAuthRepository(
        clock: clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          language: 'en',
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 884);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...fakeRepositoryOverrides(
              includeAuth: false,
              includeReview: false,
            ),
            clockProvider.overrideWithValue(clock),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            notificationPermissionProvider.overrideWithValue(
              FakeNotificationPermission(),
            ),
            buildInformationProvider.overrideWithValue(
              const BuildInformation(number: 1),
            ),
            fakeBackendProvider.overrideWithValue(backend),
            authRepositoryProvider.overrideWithValue(adminAuth),
            connectivitySourceProvider.overrideWithValue(const _AlwaysOnline()),
            reviewRepositoryProvider.overrideWithValue(raceRepo),
            initialRouteProvider.overrideWithValue(AppRoutes.adminReviews),
          ],
          child: const _LocalizedTestApp(language: 'en'),
        ),
      );
      await tester.pumpAndSettle();

      // Start loading page 2 (which contains 1-star 'Race #1').
      await tester.ensureVisible(find.byKey(const Key('reviews_load_more')));
      await tester.tap(find.byKey(const Key('reviews_load_more')));
      await tester.pump();

      // Switch filter to 1 star -> wait, switch to 5 stars so 'Race #1' must NOT appear.
      await tester.drag(
        find.byKey(const Key('admin_reviews_scroll')),
        const Offset(0, 5000),
      );
      await tester.pumpAndSettle();
      await scrollAndTap(tester, find.byKey(const Key('reviews_filter_5')));

      // Now complete the stale page 2 response containing 'Race #1'.
      final staleItem = backend
          .listOrganizationReviews(
            FakeBackend.primaryAdminUid,
            orgId: FakeBackend.primaryOrgId,
            rating: 1,
            pageSize: 20,
          )
          .items
          .single;
      completer.complete(
        ReviewPage(items: [staleItem], hasMore: false, nextCursor: null),
      );
      await tester.pumpAndSettle();

      expect(find.text('Race #1'), findsNothing);
      expect(find.text('Race #21'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _LocalizedTestApp extends ConsumerWidget {
  const _LocalizedTestApp({required this.language});

  final String language;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final locale = Locale(language);
    return MaterialApp.router(
      routerConfig: router,
      theme: PaperPassTypography.localize(PaperPassTheme.light, locale),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    );
  }
}

final class _FailingOnceAnalyticsRepository implements AnalyticsRepository {
  _FailingOnceAnalyticsRepository(this._backend);

  final FakeBackend _backend;
  var _failed = false;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    if (!_failed) {
      _failed = true;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    return _backend.queryDailyQueueStats(
      FakeBackend.primaryAdminUid,
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    );
  }
}

final class _FailingOnceReviewRepository implements ReviewRepository {
  _FailingOnceReviewRepository(this._backend);

  final FakeBackend _backend;
  var _failed = false;

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) async {
    if (!_failed) {
      _failed = true;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    final page = _backend.listOrganizationReviews(
      FakeBackend.primaryAdminUid,
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
    );
    return ReviewPage(
      items: page.items,
      hasMore: page.hasMore,
      nextCursor: null,
    );
  }

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) => throw UnimplementedError();
}

final class _AlwaysOnline implements ConnectivitySource {
  const _AlwaysOnline();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _SilentChime implements ChimePlayer {
  const _SilentChime();

  @override
  Future<void> play(String eventId) async {}
}

final class _TestConnectivity implements ConnectivitySource {
  final _changes = StreamController<bool>.broadcast();
  bool _online = true;

  set online(bool value) {
    _online = value;
    _changes.add(value);
  }

  @override
  Stream<bool> watchOnline() => Stream.multi((controller) {
    final subscription = _changes.stream.listen(controller.add);
    controller.onCancel = subscription.cancel;
    controller.add(_online);
  });

  Future<void> close() => _changes.close();
}

final class _SpyAnalyticsRepository implements AnalyticsRepository {
  _SpyAnalyticsRepository(this._backend);

  final FakeBackend _backend;
  final calls =
      <
        ({
          String orgId,
          String? queueId,
          String startDateCairo,
          String endDateCairo,
        })
      >[];

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    calls.add((
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    ));
    return _backend.queryDailyQueueStats(
      FakeBackend.primaryAdminUid,
      orgId: orgId,
      queueId: queueId,
      startDateCairo: startDateCairo,
      endDateCairo: endDateCairo,
    );
  }
}

final class _FixedStatsAnalyticsRepository implements AnalyticsRepository {
  _FixedStatsAnalyticsRepository(this._stats);

  final List<DailyQueueStats> _stats;
  String? lastStartDateCairo;
  String? lastEndDateCairo;

  @override
  Future<List<DailyQueueStats>> queryDailyQueueStats({
    required String orgId,
    String? queueId,
    required String startDateCairo,
    required String endDateCairo,
  }) async {
    lastStartDateCairo = startDateCairo;
    lastEndDateCairo = endDateCairo;
    return _stats;
  }
}

final class _FailingOnceOrgRepository implements OrganizationRepository {
  _FailingOnceOrgRepository(this._backend);

  final FakeBackend _backend;
  var _failed = false;

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) {
    if (!_failed) {
      _failed = true;
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return _backend
        .watchOrganizationAndQueues(
          CallerIdentity(
            uid: FakeBackend.primaryAdminUid,
            role: CallerRole.serviceProvider,
            displayName: 'Admin',
            lastAuthAt: DateTime.utc(2026, 12, 20, 10),
          ),
          orgId,
          includeArchived: includeArchived,
        )
        .map(LiveSnapshot.server);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _SpyReviewRepository implements ReviewRepository {
  _SpyReviewRepository(FakeBackend backend)
    : _delegate = FakeReviewRepository(
        backend: backend,
        callerUid: FakeBackend.primaryAdminUid,
        callerRole: AccountRole.serviceProvider,
      );

  final FakeReviewRepository _delegate;
  final calls =
      <
        ({
          String orgId,
          String? queueId,
          int? rating,
          int pageSize,
          bool hasCursor,
        })
      >[];

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) {
    calls.add((
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
      hasCursor: startAfterCursor != null,
    ));
    return _delegate.listOrganizationReviews(
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    );
  }

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) => _delegate.submitReview(
    ticketId: ticketId,
    rating: rating,
    comment: comment,
  );
}

final class _FailOnceNextPageReviewRepository implements ReviewRepository {
  _FailOnceNextPageReviewRepository(FakeBackend backend)
    : _delegate = FakeReviewRepository(
        backend: backend,
        callerUid: FakeBackend.primaryAdminUid,
        callerRole: AccountRole.serviceProvider,
      );

  final FakeReviewRepository _delegate;
  bool _failedNextPage = false;
  final calls =
      <({String? queueId, int? rating, int pageSize, bool hasCursor})>[];

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) async {
    calls.add((
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
      hasCursor: startAfterCursor != null,
    ));
    if (startAfterCursor != null && !_failedNextPage) {
      _failedNextPage = true;
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    return _delegate.listOrganizationReviews(
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    );
  }

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) => _delegate.submitReview(
    ticketId: ticketId,
    rating: rating,
    comment: comment,
  );
}

final class _DelayedNextPageReviewRepository implements ReviewRepository {
  _DelayedNextPageReviewRepository(FakeBackend backend, this._completer)
    : _delegate = FakeReviewRepository(
        backend: backend,
        callerUid: FakeBackend.primaryAdminUid,
        callerRole: AccountRole.serviceProvider,
      );

  final FakeReviewRepository _delegate;
  final Completer<ReviewPage> _completer;

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) {
    if (startAfterCursor != null) {
      return _completer.future;
    }
    return _delegate.listOrganizationReviews(
      orgId: orgId,
      queueId: queueId,
      rating: rating,
      pageSize: pageSize,
    );
  }

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) => _delegate.submitReview(
    ticketId: ticketId,
    rating: rating,
    comment: comment,
  );
}
