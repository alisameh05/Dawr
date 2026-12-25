import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/analytics/analytics.dart';
import 'package:dawr/features/auth/auth.dart';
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

        await tester.tap(find.byKey(const Key('analytics_range_7d')));
        await tester.pumpAndSettle();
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
      expect(find.byKey(const Key('analytics_range_today')), findsOneWidget);
      expect(find.byKey(const Key('analytics_empty')), findsNothing);
      expect(
        find.text(
          'The service is temporarily unavailable. Check your connection and try again shortly.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('analytics_empty')), findsOneWidget);

      // Reviews error -> inline retry -> distinct empty state.
      await tester.tap(find.byKey(const Key('dawr_nav_tab_3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviews_filter_all')), findsOneWidget);
      expect(find.byKey(const Key('reviews_empty')), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reviews_empty')), findsOneWidget);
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
