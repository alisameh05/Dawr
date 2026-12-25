import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/features/reviews/data/fake_review_repository.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';

void main() {
  final baseNow = DateTime.utc(2026, 12, 20, 12, 0);

  setUpAll(() async {
    await loadDawrFonts();
  });

  AuthUser makeUser(String uid) => AuthUser(
    uid: uid,
    email: '$uid@example.com',
    emailVerified: true,
    lastAuthAt: baseNow,
  );

  UserAccount makeProfile({
    required String uid,
    required AccountRole role,
    String language = 'en',
    String displayName = 'Nour Hassan',
    String? orgId,
    MemberRole? memberRole,
    List<String> assignedQueueIds = const [],
  }) => UserAccount(
    uid: uid,
    role: role,
    displayName: displayName,
    language: language,
    orgId: orgId,
    memberRole: memberRole,
    assignedQueueIds: assignedQueueIds,
    hasFcmToken: false,
    createdAt: baseNow,
    updatedAt: baseNow,
  );

  Future<
    ({
      FixedClock clock,
      FakeBackend backend,
      FakeAuthRepository auth,
      FakeCustomerTicketRepository customerRepo,
      FakeReviewRepository reviewRepo,
      _ControllableConnectivity connectivity,
      Ticket completedTicket,
    })
  >
  setupCustomer({
    String language = 'en',
    Brightness brightness = Brightness.light,
    double textScale = 1,
    bool reduceMotion = true,
    String? initialLocation,
    ReviewRepository? customReviewRepo,
    CustomerTicketRepository? customCustomerRepo,
    bool seedHistory = false,
    bool completeOne = true,
    String displayName = 'Nour Hassan',
  }) async {
    final clock = FixedClock(baseNow);
    final backend = FakeBackend(clock: clock, seedHistory: seedHistory);
    addTearDown(backend.close);

    final auth = FakeAuthRepository(
      clock: clock,
      initialUser: makeUser(FakeBackend.demoCustomerUid),
      initialProfile: makeProfile(
        uid: FakeBackend.demoCustomerUid,
        role: AccountRole.customer,
        language: language,
        displayName: displayName,
      ),
    );
    addTearDown(auth.dispose);

    final customerRepo = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: FakeBackend.demoCustomerUid,
      displayLabel: () => displayName,
    );
    final reviewRepo = FakeReviewRepository(
      backend: backend,
      callerUid: FakeBackend.demoCustomerUid,
      callerRole: AccountRole.customer,
    );
    final connectivity = _ControllableConnectivity();
    addTearDown(connectivity.close);

    Ticket? completedTicket;
    if (completeOne) {
      backend.joinQueue(
        FakeBackend.demoCustomerUid,
        displayName,
        FakeBackend.primaryCode,
      );
      backend.callNext(FakeBackend.primaryQueueId);
      clock.time = clock.time.add(const Duration(minutes: 1));
      backend.startServing(FakeBackend.primaryQueueId);
      clock.time = clock.time.add(const Duration(minutes: 3));
      completedTicket = backend.complete(FakeBackend.primaryQueueId);
    } else {
      completedTicket = Ticket(
        ticketId: 'unused',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_unused',
        orgNameAr: null,
        orgNameEn: 'Venue',
        queueNameAr: null,
        queueNameEn: 'Desk',
        ticketNumber: 'A-000',
        sequenceNumber: 0,
        isWalkIn: false,
        customerUid: FakeBackend.demoCustomerUid,
        displayLabel: displayName,
        status: TicketStatus.completed,
        joinedAt: baseNow,
        completedAt: baseNow,
        finalizedAt: baseNow,
      );
    }

    return (
      clock: clock,
      backend: backend,
      auth: auth,
      customerRepo: customerRepo,
      reviewRepo: reviewRepo,
      connectivity: connectivity,
      completedTicket: completedTicket,
    );
  }

  testWidgets(
    'sending from ReviewScreen marks History, visit details, and completion summary as Reviewed without restart and hides Customer identity from Admin',
    (tester) async {
      final env = await setupCustomer();
      final ticket = env.completedTicket;
      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: env.reviewRepo,
        initialLocation: AppRoutes.customerTicket(ticket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('live_ticket_screen'))),
      )!;

      // Completion summary shows Leave a private review (no inline card).
      expect(
        find.byKey(const Key('leave_private_review_button')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);
      await tapVisible(
        tester,
        find.byKey(const Key('leave_private_review_button')),
      );

      // Dedicated ReviewScreen hides bottom nav bar and uses star token #C27803.
      expect(find.byKey(const Key('review_screen')), findsOneWidget);
      expect(find.byKey(const Key('review_empty_view')), findsOneWidget);
      expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);

      // Comment kept when rating is missing.
      const comment = 'Quick and respectful service.';
      await tester.enterText(
        find.byKey(const Key('review_comment_field')),
        comment,
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_invalid_view')), findsOneWidget);
      expect(find.text(en.reviewRatingRequired), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('review_comment_field')))
            .controller!
            .text,
        comment,
      );

      // Pick 5 stars -> verify DESIGN.md star color #C27803 (not #FFB400).
      await tapVisible(tester, find.byKey(const Key('star_rating_5')));
      expect(find.byKey(const Key('review_ready_view')), findsOneWidget);
      expect(find.text('5/5'), findsOneWidget);
      final starIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const Key('star_rating_5')),
          matching: find.byType(Icon),
        ),
      );
      expect(starIcon.color, const Color(0xFFC27803));
      expect(starIcon.color, isNot(const Color(0xFFFFB400)));

      // Submit -> read-only sent confirmation.
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
      expect(
        find.byKey(const Key('review_submitted_confirmation')),
        findsOneWidget,
      );
      expect(find.text(en.reviewSubmitAction), findsNothing);

      // Back to completion summary -> shows Reviewed, no review action.
      await tapVisible(tester, find.byType(BackButton));
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
      expect(
        find.byKey(const Key('completion_reviewed_status')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('leave_private_review_button')),
        findsNothing,
      );

      // Go to History -> shows Reviewed, no review action.
      await tapVisible(tester, find.text(en.navCustomerHistory));
      expect(find.byKey(const Key('history_screen')), findsOneWidget);
      expect(find.text(en.historyReviewReviewed), findsOneWidget);
      expect(
        find.byKey(Key('history_review_action_${ticket.ticketId}')),
        findsNothing,
      );

      // Open visit details -> shows Reviewed, no review action.
      await tapVisible(tester, find.textContaining(ticket.ticketNumber));
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
      expect(find.text(en.historyReviewReviewed), findsOneWidget);
      expect(
        find.byKey(const Key('leave_private_review_button')),
        findsNothing,
      );

      // Switch to Admin Reviews on the same shared FakeBackend -> zero PII.
      final adminAuth = FakeAuthRepository(
        clock: env.clock,
        initialUser: makeUser(FakeBackend.primaryAdminUid),
        initialProfile: makeProfile(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
        ),
      );
      addTearDown(adminAuth.dispose);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: adminAuth,
        initialLocation: AppRoutes.adminReviews,
      );
      expect(find.text(comment), findsOneWidget);
      expect(find.text('\u2066${ticket.ticketNumber}\u2069'), findsOneWidget);
      expect(find.textContaining('Nour Hassan'), findsNothing);
      expect(find.textContaining('@example.com'), findsNothing);
      expect(find.textContaining(FakeBackend.demoCustomerUid), findsNothing);
    },
  );

  testWidgets('opens ReviewScreen directly from History and Visit details', (
    tester,
  ) async {
    final env = await setupCustomer();
    final ticket = env.completedTicket;
    await pumpDawrApp(
      tester,
      clock: env.clock,
      backend: env.backend,
      authRepository: env.auth,
      connectivity: env.connectivity,
      customerRepository: env.customerRepo,
      reviewRepository: env.reviewRepo,
      initialLocation: AppRoutes.customerHistory,
    );

    // Tap the History card's Leave a private review action directly.
    await tapVisible(
      tester,
      find.byKey(Key('history_review_action_${ticket.ticketId}')),
    );
    expect(find.byKey(const Key('review_screen')), findsOneWidget);
    expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);

    // Back returns to History.
    await tapVisible(tester, find.byType(BackButton));
    expect(find.byKey(const Key('history_screen')), findsOneWidget);

    // Tap card itself -> VisitDetailScreen -> Leave a private review.
    await tapVisible(tester, find.textContaining(ticket.ticketNumber));
    expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
    await tapVisible(
      tester,
      find.byKey(const Key('leave_private_review_button')),
    );
    expect(find.byKey(const Key('review_screen')), findsOneWidget);

    // Back returns to VisitDetailScreen.
    await tapVisible(tester, find.byType(BackButton));
    expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
  });

  testWidgets(
    'AIR-114-001 Android system Back returns to originating screen and blocks while saving',
    (tester) async {
      final env = await setupCustomer();
      final ticket = env.completedTicket;
      final gate = Completer<SubmitReviewResult>();
      final pendingRepo = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (ticketId, rating, comment) async {
          final result = await env.reviewRepo.submitReview(
            ticketId: ticketId,
            rating: rating,
            comment: comment,
          );
          return gate.future.then((_) => result);
        },
      );

      // From History.
      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: pendingRepo,
        initialLocation: AppRoutes.customerHistory,
      );
      await tapVisible(
        tester,
        find.byKey(Key('history_review_action_${ticket.ticketId}')),
      );
      expect(find.byKey(const Key('review_screen')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('history_screen')), findsOneWidget);

      // From VisitDetailScreen.
      await tapVisible(tester, find.textContaining(ticket.ticketNumber));
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const Key('leave_private_review_button')),
      );
      expect(find.byKey(const Key('review_screen')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);

      // From LiveTicketScreen completion summary (and blocked while saving).
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: pendingRepo,
        initialLocation: AppRoutes.customerTicket(ticket.ticketId),
      );
      await tapVisible(
        tester,
        find.byKey(const Key('leave_private_review_button')),
      );
      expect(find.byKey(const Key('review_screen')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);

      // Re-open, begin saving, and confirm system Back stays blocked.
      await tapVisible(
        tester,
        find.byKey(const Key('leave_private_review_button')),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;
      await tapVisible(tester, find.byKey(const Key('star_rating_4')));
      await tester.tap(find.text(en.reviewSubmitAction));
      await tester.pump();
      expect(find.byKey(const Key('review_saving_view')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byKey(const Key('review_saving_view')), findsOneWidget);
      gate.complete(
        SubmitReviewResult(
          reviewId: 'rev_pop',
          ticketId: ticket.ticketId,
          createdAt: env.clock.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-114-002 uncertain Check status disables offline and ignores offline taps',
    (tester) async {
      final env = await setupCustomer();
      final spyCustomer = _FailingRefreshTicketRepository(env.customerRepo);
      final flakyReview = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (_, _, _) async =>
            throw const ApiFailure(errorCode: 'service_unavailable'),
      );

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: spyCustomer,
        reviewRepository: flakyReview,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      await tapVisible(tester, find.byKey(const Key('star_rating_4')));
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);
      final callsBeforeOffline = spyCustomer.historyCalls;

      env.connectivity.online = false;
      await tester.pumpAndSettle();
      final checkBtn = find.widgetWithText(
        FilledButton,
        en.reviewCheckStatusAction,
      );
      expect(tester.widget<FilledButton>(checkBtn).onPressed, isNull);
      expect(find.text(en.reviewOfflineDisabled), findsOneWidget);
      await tester.tap(checkBtn);
      await tester.pumpAndSettle();
      expect(spyCustomer.historyCalls, callsBeforeOffline);

      env.connectivity.online = true;
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(checkBtn).onPressed, isNotNull);
    },
  );

  testWidgets(
    'AIR-114-003 unknown review deep link reads only page 1 of history',
    (tester) async {
      final env = await setupCustomer(seedHistory: true, completeOne: false);
      final spyCustomer = _FailingRefreshTicketRepository(env.customerRepo);

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: spyCustomer,
        reviewRepository: env.reviewRepo,
        initialLocation: AppRoutes.customerReview('nonexistent_ticket'),
      );
      expect(find.byKey(const Key('review_unavailable_view')), findsOneWidget);
      expect(spyCustomer.paginatedHistoryCalls, 0);
    },
  );

  testWidgets('saving locks the form until the request completes', (
    tester,
  ) async {
    final env = await setupCustomer();
    final gate = Completer<SubmitReviewResult>();
    final pendingRepo = _DelegatingReviewRepository(
      onSubmit: (ticketId, rating, comment) async {
        final result = await env.reviewRepo.submitReview(
          ticketId: ticketId,
          rating: rating,
          comment: comment,
        );
        return gate.future.then((_) => result);
      },
      delegate: env.reviewRepo,
    );

    await pumpDawrApp(
      tester,
      clock: env.clock,
      backend: env.backend,
      authRepository: env.auth,
      connectivity: env.connectivity,
      customerRepository: env.customerRepo,
      reviewRepository: pendingRepo,
      initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
    );
    final en = AppLocalizations.of(
      tester.element(find.byKey(const Key('review_screen'))),
    )!;

    await tapVisible(tester, find.byKey(const Key('star_rating_4')));
    await tester.tap(find.text(en.reviewSubmitAction));
    await tester.pump();

    expect(find.byKey(const Key('review_saving_view')), findsOneWidget);
    expect(find.text(en.reviewSavingAction), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('review_comment_field')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, en.reviewSavingAction),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, en.reviewNotNowAction),
          )
          .onPressed,
      isNull,
    );

    gate.complete(
      SubmitReviewResult(
        reviewId: 'rev_test',
        ticketId: env.completedTicket.ticketId,
        createdAt: env.clock.now(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
  });

  testWidgets('allows review at exactly 24 hours', (tester) async {
    final env = await setupCustomer();
    env.clock.time = env.completedTicket.completedAt!.add(
      const Duration(hours: 24),
    );

    await pumpDawrApp(
      tester,
      clock: env.clock,
      backend: env.backend,
      authRepository: env.auth,
      connectivity: env.connectivity,
      customerRepository: env.customerRepo,
      reviewRepository: env.reviewRepo,
      initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
    );
    final en = AppLocalizations.of(
      tester.element(find.byKey(const Key('review_screen'))),
    )!;

    expect(find.byKey(const Key('review_empty_view')), findsOneWidget);
    await tapVisible(tester, find.byKey(const Key('star_rating_3')));
    await tapVisible(tester, find.text(en.reviewSubmitAction));
    expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
  });

  testWidgets(
    'window expiring while form is open switches to expired without sending',
    (tester) async {
      final env = await setupCustomer();
      var submitCalls = 0;
      final spyRepo = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (ticketId, rating, comment) {
          submitCalls++;
          return env.reviewRepo.submitReview(
            ticketId: ticketId,
            rating: rating,
            comment: comment,
          );
        },
      );

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: spyRepo,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      await tapVisible(tester, find.byKey(const Key('star_rating_5')));
      // Advance past 24h while form is open and tap Submit immediately before tick.
      env.clock.time = env.completedTicket.completedAt!.add(
        const Duration(hours: 24, seconds: 1),
      );
      await tester.tap(find.text(en.reviewSubmitAction));
      await tester.pumpAndSettle();

      expect(submitCalls, 0);
      expect(find.byKey(const Key('review_expired_view')), findsOneWidget);
      expect(find.text(en.reviewExpiredTitle), findsOneWidget);
    },
  );

  testWidgets(
    'review_window_expired and review_already_submitted map to expired and sent states',
    (tester) async {
      final env = await setupCustomer();
      final alreadyRepo = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (_, _, _) async =>
            throw const ApiFailure(errorCode: 'review_already_submitted'),
      );

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: alreadyRepo,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      await tapVisible(tester, find.byKey(const Key('star_rating_4')));
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
      // AIR-114-004: rejected draft rating must not be shown as submitted.
      expect(find.byType(DawrStarRating), findsNothing);

      // History reflects Reviewed even after review_already_submitted.
      await tapVisible(tester, find.text(en.historyBackToHistory));
      expect(find.text(en.historyReviewReviewed), findsOneWidget);

      // Now verify review_window_expired from the server.
      final env2 = await setupCustomer();
      final expiredRepo = _DelegatingReviewRepository(
        delegate: env2.reviewRepo,
        onSubmit: (_, _, _) async =>
            throw const ApiFailure(errorCode: 'review_window_expired'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpDawrApp(
        tester,
        clock: env2.clock,
        backend: env2.backend,
        authRepository: env2.auth,
        connectivity: env2.connectivity,
        customerRepository: env2.customerRepo,
        reviewRepository: expiredRepo,
        initialLocation: AppRoutes.customerReview(
          env2.completedTicket.ticketId,
        ),
      );
      await tapVisible(tester, find.byKey(const Key('star_rating_4')));
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_expired_view')), findsOneWidget);
    },
  );

  testWidgets(
    'reply lost after saving on server keeps draft, checks Ticket.reviewed, and lands on sent without resending',
    (tester) async {
      final env = await setupCustomer();
      var submitCalls = 0;
      final lostReplyRepo = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (ticketId, rating, comment) async {
          submitCalls++;
          // Commit on server first, then lose the response.
          await env.reviewRepo.submitReview(
            ticketId: ticketId,
            rating: rating,
            comment: comment,
          );
          throw const ApiFailure(errorCode: 'service_unavailable');
        },
      );

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: lostReplyRepo,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      const draft = 'Saved on server, reply dropped.';
      await tapVisible(tester, find.byKey(const Key('star_rating_5')));
      await tester.enterText(
        find.byKey(const Key('review_comment_field')),
        draft,
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(en.reviewSubmitAction));

      // Uncertain state keeps the draft locked and does not resend.
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);
      expect(find.text(en.reviewUncertainTitle), findsOneWidget);
      expect(find.text('5/5'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('review_comment_field')))
            .controller!
            .text,
        draft,
      );
      expect(submitCalls, 1);

      // Check status reads the Ticket's reviewed flag (true) -> sent state.
      await tapVisible(tester, find.text(en.reviewCheckStatusAction));
      expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
      expect(submitCalls, 1);

      // History also shows Reviewed immediately.
      await tapVisible(tester, find.text(en.historyBackToHistory));
      expect(find.text(en.historyReviewReviewed), findsOneWidget);
    },
  );

  testWidgets(
    'unconfirmed result not saved on server keeps draft and unlocks after Check status',
    (tester) async {
      final env = await setupCustomer();
      var shouldFail = true;
      var submitCalls = 0;
      final flakyRepo = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (ticketId, rating, comment) async {
          submitCalls++;
          if (shouldFail) {
            shouldFail = false;
            throw const ApiFailure(errorCode: 'service_unavailable');
          }
          return env.reviewRepo.submitReview(
            ticketId: ticketId,
            rating: rating,
            comment: comment,
          );
        },
      );

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: env.customerRepo,
        reviewRepository: flakyRepo,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      const draft = 'Keep this draft please.';
      await tapVisible(tester, find.byKey(const Key('star_rating_3')));
      await tester.enterText(
        find.byKey(const Key('review_comment_field')),
        draft,
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);

      await tapVisible(tester, find.text(en.reviewCheckStatusAction));
      expect(find.byKey(const Key('review_ready_view')), findsOneWidget);
      expect(find.text('3/5'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('review_comment_field')))
            .controller!
            .text,
        draft,
      );

      // Manual retry now succeeds.
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_sent_view')), findsOneWidget);
      expect(submitCalls, 2);
    },
  );

  testWidgets(
    'check status failure stays uncertain with draft intact and live clock tick expires open form',
    (tester) async {
      final env = await setupCustomer();
      final flakyReview = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (_, _, _) async =>
            throw const ApiFailure(errorCode: 'service_unavailable'),
      );
      final failingRefresh = _FailingRefreshTicketRepository(env.customerRepo);

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: failingRefresh,
        reviewRepository: flakyReview,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      const draft = 'Preserve during check failure.';
      await tapVisible(tester, find.byKey(const Key('star_rating_2')));
      await tester.enterText(
        find.byKey(const Key('review_comment_field')),
        draft,
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);

      failingRefresh.failHistory = true;
      await tapVisible(tester, find.text(en.reviewCheckStatusAction));
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);
      expect(find.text(en.reviewCheckStatusFailed), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('review_comment_field')))
            .controller!
            .text,
        draft,
      );

      // Refresh succeeds now -> returns to form with draft intact.
      failingRefresh.failHistory = false;
      await tapVisible(tester, find.text(en.reviewCheckStatusAction));
      expect(find.byKey(const Key('review_ready_view')), findsOneWidget);

      // Crossing 24 hours triggers reviewClockProvider -> transitions live.
      env.clock.time = env.completedTicket.completedAt!.add(
        const Duration(hours: 24, seconds: 1),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_expired_view')), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-114-005 reviewClockProvider cancels and disposes once window expires',
    (tester) async {
      final clock = FixedClock(baseNow);
      final ticket = Ticket(
        ticketId: 'tkt_clock_1',
        queueId: FakeBackend.primaryQueueId,
        orgId: FakeBackend.primaryOrgId,
        sessionId: 'ses_clock',
        orgNameAr: null,
        orgNameEn: 'Venue',
        queueNameAr: null,
        queueNameEn: 'Desk',
        ticketNumber: 'A-015',
        sequenceNumber: 15,
        isWalkIn: false,
        customerUid: FakeBackend.demoCustomerUid,
        displayLabel: 'Nour',
        status: TicketStatus.completed,
        joinedAt: baseNow.subtract(const Duration(minutes: 10)),
        completedAt: baseNow,
        finalizedAt: baseNow,
      );
      final ticks = StreamController<DateTime>.broadcast();
      var disposed = false;
      addTearDown(ticks.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            clockProvider.overrideWithValue(clock),
            connectivitySourceProvider.overrideWithValue(
              const _AlwaysOnlineSource(),
            ),
            reviewClockProvider.overrideWith((ref) {
              ref.onDispose(() => disposed = true);
              return ticks.stream;
            }),
          ],
          child: MaterialApp(
            theme: PaperPassTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ReviewScreen(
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
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_empty_view')), findsOneWidget);
      expect(disposed, isFalse);

      clock.time = baseNow.add(const Duration(hours: 24, seconds: 1));
      ticks.add(clock.time);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('review_expired_view')), findsOneWidget);
      expect(disposed, isTrue);
    },
  );

  testWidgets(
    'non-completed finalized visits (auto-closed, missed, canceled) show unavailable',
    (tester) async {
      final env = await setupCustomer(completeOne: false);
      // Auto-closed
      final autoTicket = env.backend.joinQueue(
        FakeBackend.demoCustomerUid,
        'Nour Hassan',
        FakeBackend.primaryCode,
      );
      env.backend
        ..callNext(FakeBackend.primaryQueueId)
        ..startServing(FakeBackend.primaryQueueId)
        ..autoCloseServing(FakeBackend.primaryQueueId);
      // Missed
      final missedTicket = env.backend.joinQueue(
        FakeBackend.demoCustomerUid,
        'Nour Hassan',
        FakeBackend.primaryCode,
      );
      env.backend
        ..callNext(FakeBackend.primaryQueueId)
        ..skip(FakeBackend.primaryQueueId);
      // Canceled
      final canceledTicket = env.backend.joinQueue(
        FakeBackend.demoCustomerUid,
        'Nour Hassan',
        FakeBackend.primaryCode,
      );
      env.backend.cancelTicket(
        FakeBackend.demoCustomerUid,
        canceledTicket.ticketId,
      );

      for (final ticket in [autoTicket, missedTicket, canceledTicket]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await pumpDawrApp(
          tester,
          clock: env.clock,
          backend: env.backend,
          authRepository: env.auth,
          connectivity: env.connectivity,
          customerRepository: env.customerRepo,
          reviewRepository: env.reviewRepo,
          initialLocation: AppRoutes.customerReview(ticket.ticketId),
        );
        expect(
          find.byKey(const Key('review_unavailable_view')),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'AIR-114-006 ReviewScreen exposes one live-region announcement across sent, offline, uncertain, check-failed, and expired states',
    (tester) async {
      final semantics = tester.ensureSemantics();
      int liveRegionCount() => find.semantics
          .byPredicate((node) => node.flagsCollection.isLiveRegion)
          .evaluate()
          .length;

      final env = await setupCustomer();
      final flakyReview = _DelegatingReviewRepository(
        delegate: env.reviewRepo,
        onSubmit: (_, _, _) async =>
            throw const ApiFailure(errorCode: 'service_unavailable'),
      );
      final failingRefresh = _FailingRefreshTicketRepository(env.customerRepo);

      await pumpDawrApp(
        tester,
        clock: env.clock,
        backend: env.backend,
        authRepository: env.auth,
        connectivity: env.connectivity,
        customerRepository: failingRefresh,
        reviewRepository: flakyReview,
        initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
      );
      final en = AppLocalizations.of(
        tester.element(find.byKey(const Key('review_screen'))),
      )!;

      // Offline on form -> OfflineBanner alone announces.
      env.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(liveRegionCount(), 1);

      // Reconnect, submit -> uncertain announces once.
      env.connectivity.online = true;
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const Key('star_rating_5')));
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(find.byKey(const Key('review_uncertain_view')), findsOneWidget);
      expect(liveRegionCount(), 1);

      // Going offline while uncertain -> OfflineBanner alone announces.
      env.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(liveRegionCount(), 1);

      // Reconnect and fail Check status -> check-failed alert alone announces.
      env.connectivity.online = true;
      await tester.pumpAndSettle();
      failingRefresh.failHistory = true;
      await tapVisible(tester, find.text(en.reviewCheckStatusAction));
      expect(find.text(en.reviewCheckStatusFailed), findsOneWidget);
      expect(liveRegionCount(), 1);

      // Sent state announces once.
      final env2 = await setupCustomer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpDawrApp(
        tester,
        clock: env2.clock,
        backend: env2.backend,
        authRepository: env2.auth,
        connectivity: env2.connectivity,
        customerRepository: env2.customerRepo,
        reviewRepository: env2.reviewRepo,
        initialLocation: AppRoutes.customerReview(
          env2.completedTicket.ticketId,
        ),
      );
      await tapVisible(tester, find.byKey(const Key('star_rating_5')));
      await tapVisible(tester, find.text(en.reviewSubmitAction));
      expect(
        tester
            .getSemantics(
              find.byKey(const Key('review_submitted_confirmation')),
            )
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      expect(liveRegionCount(), 1);

      // Expired state announces once.
      final env3 = await setupCustomer();
      env3.clock.time = env3.completedTicket.completedAt!.add(
        const Duration(hours: 24, seconds: 1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await pumpDawrApp(
        tester,
        clock: env3.clock,
        backend: env3.backend,
        authRepository: env3.auth,
        connectivity: env3.connectivity,
        customerRepository: env3.customerRepo,
        reviewRepository: env3.reviewRepo,
        initialLocation: AppRoutes.customerReview(
          env3.completedTicket.ticketId,
        ),
      );
      expect(find.byKey(const Key('review_expired_view')), findsOneWidget);
      expect(liveRegionCount(), 1);
      semantics.dispose();
    },
  );

  testWidgets(
    'ineligible, unknown, and foreign tickets show the same unavailable state',
    (tester) async {
      final env = await setupCustomer(completeOne: false);
      final foreign = env.backend.joinQueue(
        'other_cust',
        'Mona',
        FakeBackend.primaryCode,
      );
      env.backend
        ..callNext(FakeBackend.primaryQueueId)
        ..startServing(FakeBackend.primaryQueueId)
        ..complete(FakeBackend.primaryQueueId);

      for (final id in ['nonexistent_ticket', foreign.ticketId]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await pumpDawrApp(
          tester,
          clock: env.clock,
          backend: env.backend,
          authRepository: env.auth,
          connectivity: env.connectivity,
          customerRepository: env.customerRepo,
          reviewRepository: env.reviewRepo,
          initialLocation: AppRoutes.customerReview(id),
        );
        expect(
          find.byKey(const Key('review_unavailable_view')),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets('Staff cannot open the Customer review route', (tester) async {
    final env = await setupCustomer();
    final staffAuth = FakeAuthRepository(
      clock: env.clock,
      initialUser: makeUser('staff_1'),
      initialProfile: makeProfile(
        uid: 'staff_1',
        role: AccountRole.serviceProvider,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      ),
    );
    addTearDown(staffAuth.dispose);

    await pumpDawrApp(
      tester,
      clock: env.clock,
      backend: env.backend,
      authRepository: staffAuth,
      initialLocation: AppRoutes.customerReview(env.completedTicket.ticketId),
    );
    expect(find.byKey(const Key('dawr_staff_shell')), findsOneWidget);
    expect(find.byKey(const Key('review_screen')), findsNothing);
  });

  testWidgets('reduced motion settles checking state without spinner', (
    tester,
  ) async {
    final clock = FixedClock(baseNow);
    final ticket = Ticket(
      ticketId: 'tkt_check_1',
      queueId: FakeBackend.primaryQueueId,
      orgId: FakeBackend.primaryOrgId,
      sessionId: 'ses_1',
      orgNameAr: 'عيادة النيل',
      orgNameEn: 'Nile Clinic',
      queueNameAr: 'الاستقبال',
      queueNameEn: 'Reception',
      ticketNumber: 'A-014',
      sequenceNumber: 14,
      isWalkIn: false,
      customerUid: FakeBackend.demoCustomerUid,
      displayLabel: 'Nour',
      status: TicketStatus.completed,
      joinedAt: baseNow.subtract(const Duration(minutes: 10)),
      completedAt: baseNow,
      finalizedAt: baseNow,
    );
    final gate = Completer<Ticket?>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [clockProvider.overrideWithValue(clock)],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: PaperPassTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ReviewScreen(
              ticketId: ticket.ticketId,
              loadTicket: (_) => gate.future,
              refreshTicket: (_) async => ticket,
              onReviewed: (_) {},
              onBack: () {},
              onBackToHistory: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('review_check_view')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    gate.complete(ticket);
    await tester.pumpAndSettle();
  });

  for (final brightness in Brightness.values) {
    for (final language in ['en', 'ar']) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'ReviewScreen renders without overflow at ${brightness.name}_${language}_${scale.toInt()}x with 48dp targets',
          (tester) async {
            final env = await setupCustomer(language: language);
            await pumpDawrApp(
              tester,
              clock: env.clock,
              backend: env.backend,
              authRepository: env.auth,
              connectivity: env.connectivity,
              customerRepository: env.customerRepo,
              reviewRepository: env.reviewRepo,
              initialLocation: AppRoutes.customerReview(
                env.completedTicket.ticketId,
              ),
              locales: [Locale(language)],
              brightness: brightness,
              textScale: scale,
              reduceMotion: true,
            );

            final screen = find.byKey(const Key('review_screen'));
            expect(screen, findsOneWidget);
            expect(
              Directionality.of(tester.element(screen)),
              language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            );
            for (var star = 1; star <= 5; star++) {
              final size = tester.getSize(find.byKey(Key('star_rating_$star')));
              expect(size.width, greaterThanOrEqualTo(48));
              expect(size.height, greaterThanOrEqualTo(48));
            }
            expect(
              find.text(language == 'ar' ? '٠ / ٣٠٠' : '0 / 300'),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }
}

final class _FailingRefreshTicketRepository
    implements CustomerTicketRepository {
  _FailingRefreshTicketRepository(this._delegate);

  final CustomerTicketRepository _delegate;
  bool failHistory = false;
  int historyCalls = 0;
  int paginatedHistoryCalls = 0;

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      _delegate.cancelTicket(ticketId);

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => _delegate.joinQueue(codeOrUrl);

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    historyCalls++;
    if (startAfterCursor != null) paginatedHistoryCalls++;
    if (failHistory) {
      throw const ApiFailure(errorCode: 'service_unavailable');
    }
    return _delegate.listCustomerTicketHistory(
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    );
  }

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _delegate.lookupQueue(codeOrUrl);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _delegate.readAlertThreshold(queueId);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _delegate.watchCustomerActiveTickets();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _delegate.watchPublicQueueProjection(queueId);
}

final class _DelegatingReviewRepository implements ReviewRepository {
  _DelegatingReviewRepository({required this.delegate, required this.onSubmit});

  final ReviewRepository delegate;
  final Future<SubmitReviewResult> Function(
    String ticketId,
    int rating,
    String? comment,
  )
  onSubmit;

  @override
  Future<SubmitReviewResult> submitReview({
    required String ticketId,
    required int rating,
    String? comment,
  }) => onSubmit(ticketId, rating, comment);

  @override
  Future<ReviewPage> listOrganizationReviews({
    required String orgId,
    String? queueId,
    int? rating,
    int pageSize = ReviewContractLimits.defaultPageSize,
    ReviewCursor? startAfterCursor,
  }) => delegate.listOrganizationReviews(
    orgId: orgId,
    queueId: queueId,
    rating: rating,
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );
}

final class _AlwaysOnlineSource implements ConnectivitySource {
  const _AlwaysOnlineSource();

  @override
  Stream<bool> watchOnline() => Stream.value(true);
}

final class _ControllableConnectivity implements ConnectivitySource {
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
