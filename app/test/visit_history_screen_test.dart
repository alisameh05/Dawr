import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/customer_ticket.dart';
import 'package:dawr/features/customer_ticket/data/fake_customer_ticket_repository.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/snapshot_repository.dart';
import 'support/ticket_harness.dart';
import 'support/variants.dart';

final class _PagedHistoryRepository implements CustomerTicketRepository {
  _PagedHistoryRepository(this._delegate);

  final CustomerTicketRepository _delegate;
  Completer<void>? gate;
  int calls = 0;
  int? failOnCall;
  Object failure = const ApiFailure(errorCode: 'service_unavailable');
  TicketHistoryPage? Function(int call, TicketHistoryCursor? cursor)?
  pageOverride;

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) async {
    calls++;
    final currentCall = calls;
    await gate?.future;
    if (failOnCall == currentCall) {
      failOnCall = null;
      throw failure;
    }
    if (pageOverride?.call(currentCall, startAfterCursor) case final page?) {
      return page;
    }
    return _delegate.listCustomerTicketHistory(
      pageSize: pageSize,
      startAfterCursor: startAfterCursor,
    );
  }

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _delegate.watchCustomerActiveTickets();

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _delegate.watchPublicQueueProjection(queueId);

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _delegate.lookupQueue(codeOrUrl);

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => _delegate.joinQueue(codeOrUrl);

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      _delegate.cancelTicket(ticketId);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _delegate.readAlertThreshold(queueId);
}

final class _FakeCursor implements TicketHistoryCursor {
  const _FakeCursor(this.id);
  final String id;
}

Ticket _visit(
  String id, {
  required String number,
  required TicketStatus status,
  required DateTime finalizedAt,
  String? orgNameAr = 'شؤون الطلاب - كلية الهندسة',
  String? orgNameEn = 'Engineering Student Affairs Office',
  String? queueNameAr = 'شباك الشهادات',
  String? queueNameEn = 'Certificates Window',
  int? waitSeconds,
  bool reviewed = false,
}) => Ticket(
  ticketId: id,
  queueId: 'que_certificates',
  orgId: 'org_university',
  sessionId: 'ses_$id',
  orgNameAr: orgNameAr,
  orgNameEn: orgNameEn,
  queueNameAr: queueNameAr,
  queueNameEn: queueNameEn,
  ticketNumber: number,
  sequenceNumber: 1,
  isWalkIn: false,
  customerUid: FakeBackend.demoCustomerUid,
  displayLabel: 'Demo customer',
  status: status,
  joinedAt: finalizedAt.subtract(Duration(seconds: (waitSeconds ?? 300) + 120)),
  calledAt: status.isCompleted
      ? finalizedAt.subtract(const Duration(seconds: 150))
      : null,
  servingStartedAt: status.isCompleted
      ? finalizedAt.subtract(const Duration(seconds: 120))
      : null,
  completedAt: status.isCompleted ? finalizedAt : null,
  finalizedAt: finalizedAt,
  waitDurationSeconds: status.isCompleted ? waitSeconds : null,
  serviceDurationSeconds: status == TicketStatus.completed ? 120 : null,
  reviewed: reviewed,
);

FakeAuthRepository _demoAuth(Clock clock, {String language = 'en'}) =>
    FakeAuthRepository(
      clock: clock,
      initialUser: AuthUser(
        uid: FakeBackend.demoCustomerUid,
        lastAuthAt: clock.now(),
      ),
      initialProfile: UserAccount(
        uid: FakeBackend.demoCustomerUid,
        role: AccountRole.customer,
        displayName: 'Demo customer',
        language: language,
        orgId: null,
        memberRole: null,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: clock.now(),
        updatedAt: clock.now(),
      ),
    );

void main() {
  setUpAll(loadDawrFonts);

  final en = lookupAppLocalizations(const Locale('en'));

  testWidgets(
    'shows loading, error retry, session expired, and empty leading to join',
    (tester) async {
      final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final repo = _PagedHistoryRepository(base)
        ..gate = Completer<void>()
        ..failOnCall = 1;

      final auth = customerAuth(clock);
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        customerRepository: repo,
        initialLocation: AppRoutes.customerHistory,
        settle: false,
      );
      await tester.pump();
      await tester.pump();
      expect(find.text(en.historyLoading), findsOneWidget);

      repo.gate!.complete();
      repo.gate = null;
      await tester.pumpAndSettle();
      expect(find.text(en.historyErrorTitle), findsOneWidget);
      expect(find.text(en.ticketRetry), findsOneWidget);

      // Retry succeeds and shows empty state leading to join screen.
      await tapVisible(tester, find.text(en.ticketRetry));
      expect(find.text(en.historyEmptyTitle), findsOneWidget);
      await tapVisible(tester, find.text(en.historyJoinAction));
      expect(find.byKey(const Key('join_code_screen')), findsOneWidget);
    },
  );

  testWidgets('unauthenticated history read shows session expired', (
    tester,
  ) async {
    final clock = FixedClock(DateTime.utc(2026, 12, 20, 12));
    final backend = FakeBackend(clock: clock, seedHistory: false);
    addTearDown(backend.close);
    final base = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: 'c1',
      displayLabel: () => 'Nour',
    );
    final repo = _PagedHistoryRepository(base)
      ..failOnCall = 1
      ..failure = const ApiFailure(errorCode: 'unauthenticated');

    await pumpRepository(
      tester,
      repo,
      clock: clock,
      initialLocation: AppRoutes.customerHistory,
    );
    expect(find.text(en.ticketSessionExpiredTitle), findsOneWidget);
  });

  testWidgets(
    'groups by Cairo date including just after midnight, shows wait only when served, hides internal auto-closed reason and review actions',
    (tester) async {
      // 2026-12-21 10:00 UTC = 12:00 EET (Cairo winter UTC+2).
      final now = DateTime.utc(2026, 12, 21, 10);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: FakeBackend.demoCustomerUid,
        displayLabel: () => 'Demo customer',
      );
      final repo = _PagedHistoryRepository(base)
        ..pageOverride = (_, _) => TicketHistoryPage(
          hasMore: false,
          nextCursor: null,
          items: [
            // 2026-12-20 22:15 UTC = 2026-12-21 00:15 Cairo (Today!).
            _visit(
              'eligible',
              number: 'A-101',
              status: TicketStatus.completed,
              finalizedAt: DateTime.utc(2026, 12, 20, 22, 15),
              waitSeconds: 20, // min 1 minute
            ),
            _visit(
              'reviewed',
              number: 'A-102',
              status: TicketStatus.completed,
              finalizedAt: DateTime.utc(2026, 12, 20, 21, 45),
              waitSeconds: 480, // 8 minutes
              reviewed: true,
            ),
            _visit(
              'auto',
              number: 'A-103',
              status: TicketStatus.completedAutoClosed,
              finalizedAt: DateTime.utc(2026, 12, 19, 10),
              waitSeconds: 360, // 6 minutes
            ),
            _visit(
              'closed_window',
              number: 'A-104',
              status: TicketStatus.completed,
              finalizedAt: DateTime.utc(2026, 12, 18, 10),
              waitSeconds: 240,
            ),
            _visit(
              'missed',
              number: 'A-105',
              status: TicketStatus.missed,
              finalizedAt: DateTime.utc(2026, 12, 18, 9),
              waitSeconds: 600,
            ),
            _visit(
              'canceled',
              number: 'A-106',
              status: TicketStatus.canceled,
              finalizedAt: DateTime.utc(2026, 12, 18, 8),
              waitSeconds: 600,
            ),
            _visit(
              'too_old',
              number: 'A-999',
              status: TicketStatus.completed,
              finalizedAt: now.subtract(const Duration(days: 366)),
              waitSeconds: 180,
            ),
          ],
        );

      final auth = _demoAuth(clock);
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        customerRepository: repo,
        initialLocation: AppRoutes.customerHistory,
      );

      // Today header is Dec 21, 2026 in Cairo (contains 22:15 UTC visit).
      expect(find.text('Today · December 21, 2026'), findsOneWidget);
      expect(find.text('December 20, 2026'), findsOneWidget);

      // Cutoff hides 366-day-old visit.
      expect(find.textContaining('A-999'), findsNothing);

      // Wait shown only when served, minimum 1 min.
      expect(find.text('Waited 1 minute'), findsOneWidget);
      expect(find.text('Waited 8 minutes'), findsOneWidget);

      // completed_auto_closed reads as Completed with no internal reason.
      expect(find.textContaining('auto_closed'), findsNothing);
      expect(find.textContaining('auto-closed'), findsNothing);

      // Scroll through the list to verify older Cairo dates and Review states.
      final historyScrollable = find.descendant(
        of: find.byKey(const Key('history_list')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('December 19, 2026'),
        150,
        scrollable: historyScrollable,
      );
      expect(find.text('December 19, 2026'), findsOneWidget);
      expect(find.text('Waited 6 minutes'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('December 18, 2026'),
        150,
        scrollable: historyScrollable,
      );
      expect(find.text('December 18, 2026'), findsOneWidget);
      expect(find.text('Waited 10 minutes'), findsNothing);
      await tester.scrollUntilVisible(
        find.text(en.historyReviewWindowClosed),
        150,
        scrollable: historyScrollable,
      );
      expect(find.text(en.historyReviewWindowClosed), findsOneWidget);
      expect(find.byKey(const Key('review_screen')), findsNothing);
      expect(find.text(en.reviewSubmitAction), findsNothing);

      // Scroll back up to verify top Cairo dates & Review statuses.
      await tester.scrollUntilVisible(
        find.text(en.historyReviewEligible),
        -150,
        scrollable: historyScrollable,
      );
      expect(find.text(en.historyReviewEligible), findsOneWidget);
      expect(find.text(en.historyReviewReviewed), findsOneWidget);

      // Open eligible visit detail -> bottom nav bar hidden, deadline shown.
      await tester.scrollUntilVisible(
        find.textContaining('A-101'),
        -150,
        scrollable: historyScrollable,
      );
      await tapVisible(tester, find.textContaining('A-101'));
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
      expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);
      expect(
        find.textContaining('You can leave a private review until'),
        findsOneWidget,
      );
      expect(find.textContaining('December 22, 2026'), findsOneWidget);
      expect(
        find.byKey(const Key('leave_private_review_button')),
        findsOneWidget,
      );
      expect(find.text(en.reviewSubmitAction), findsNothing);

      // Back returns to History tab with navigation bar visible.
      await tapVisible(tester, find.byType(BackButton));
      expect(find.byKey(const Key('history_screen')), findsOneWidget);
      expect(find.byKey(const Key('dawr_customer_shell')), findsOneWidget);
    },
  );

  testWidgets(
    'loads page 2 on scroll, keeps loaded visits on failure with inline retry, and stays readable offline',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: FakeBackend.demoCustomerUid,
        displayLabel: () => 'Demo customer',
      );
      final repo = _PagedHistoryRepository(base)..failOnCall = 2;
      final connectivity = TestConnectivity();
      addTearDown(connectivity.close);

      final auth = _demoAuth(clock);
      addTearDown(auth.dispose);
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        customerRepository: repo,
        connectivity: connectivity,
        initialLocation: AppRoutes.customerHistory,
      );

      // Page 1 loaded (20 items), first visit visible.
      expect(repo.calls, 1);
      expect(find.textContaining('C-011'), findsOneWidget);

      // Scroll to bottom -> page 2 fails, keeps loaded items, offers inline retry.
      final historyScrollable = find.descendant(
        of: find.byKey(const Key('history_list')),
        matching: find.byType(Scrollable),
      );
      final pos = tester.state<ScrollableState>(historyScrollable).position;
      for (var i = 0; i < 15; i++) {
        pos.jumpTo(pos.maxScrollExtent);
        await tester.pumpAndSettle();
        if (find.text(en.historyLoadMoreFailed).evaluate().isNotEmpty) break;
      }
      expect(repo.calls, 2);
      expect(find.text(en.historyLoadMoreFailed), findsOneWidget);
      expect(find.text(en.ticketRetry), findsOneWidget);

      // Retry loads page 2 (total 25 visits).
      await tapVisible(tester, find.text(en.ticketRetry));
      expect(repo.calls, 3);
      expect(find.text(en.historyLoadMoreFailed), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('C-035'),
        400,
        scrollable: historyScrollable,
        maxScrolls: 20,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('C-035'), findsOneWidget);

      // Going offline keeps loaded visits readable.
      connectivity.online = false;
      await tester.pumpAndSettle();
      expect(find.textContaining('C-035'), findsOneWidget);
    },
  );

  testWidgets(
    'a Ticket recalled during this session leaves History and shows a banner opening its Live Ticket',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final joined = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      backend.callNext(joined.queueId);

      await pumpRepository(
        tester,
        base,
        clock: clock,
        initialLocation: AppRoutes.customerHistory,
      );
      // This app session observes the Ticket become Missed.
      backend.skip(joined.queueId);
      await tester.pumpAndSettle();

      // The Missed Ticket appears in History.
      expect(
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
        findsOneWidget,
      );
      expect(find.text(en.historyRecallBannerTitle), findsNothing);

      // Staff recalls it during this session.
      backend.recall(joined.ticketId);
      await tester.pumpAndSettle();

      // Leaves History list and shows recall banner leading to Live Ticket.
      expect(
        find.byKey(ValueKey('history_recall_banner_${joined.ticketId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
        findsNothing,
      );
      await tapVisible(tester, find.text(en.historyOpenLiveTicket));
      expect(find.byKey(const Key('live_ticket_screen')), findsOneWidget);
      expect(find.textContaining(joined.ticketNumber), findsWidgets);
    },
  );

  testWidgets(
    'pre-session Missed Ticket recalled leaves History with banner, and completing it replaces stale Missed',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final joined = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      backend.callNext(joined.queueId);
      backend.skip(joined.queueId);

      // Open History AFTER the Ticket was already Missed.
      await pumpRepository(
        tester,
        base,
        clock: clock,
        initialLocation: AppRoutes.customerHistory,
      );
      expect(
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
        findsOneWidget,
      );

      // Recall -> leaves History and shows banner.
      backend.recall(joined.ticketId);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('history_recall_banner_${joined.ticketId}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
        findsNothing,
      );

      // Serve and complete -> replaces stale Missed with Completed + wait + Review status.
      clock.time = clock.time.add(const Duration(minutes: 2));
      backend.startServing(joined.queueId);
      clock.time = clock.time.add(const Duration(minutes: 3));
      backend.complete(joined.queueId);
      await tester.pumpAndSettle();
      expect(find.text(en.historyRecallBannerTitle), findsNothing);
      expect(
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
        findsOneWidget,
      );
      expect(find.text(en.ticketStatusCompleted), findsOneWidget);
      expect(find.text('Waited 2 minutes'), findsOneWidget);
      expect(find.text(en.historyReviewEligible), findsOneWidget);
    },
  );

  testWidgets(
    'deep-linked visit detail handles page-2 lookup and unavailable',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final auth = _demoAuth(clock);
      addTearDown(auth.dispose);

      // Visit on page 2 (demo_tkt_0025 is the 25th visit, older than page 1).
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistoryVisit('demo_tkt_0025'),
      );
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
      expect(find.byKey(const Key('dawr_customer_shell')), findsNothing);
      expect(find.textContaining('C-035'), findsOneWidget);

      // Visit older than 12 months shows unavailable state.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistoryVisit('demo_tkt_0026'),
      );
      expect(find.text(en.historyDetailUnavailableTitle), findsOneWidget);
    },
  );

  testWidgets(
    'AIR-113-001 VisitDetailScreen never shows stale Missed after recall to serving or on deep-linked recall',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final joined = backend.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      backend.callNext(joined.queueId);
      backend.skip(joined.queueId);

      // (1) Open VisitDetailScreen on Missed visit, recall -> serving.
      await pumpRepository(
        tester,
        base,
        clock: clock,
        initialLocation: AppRoutes.customerHistory,
      );
      await tapVisible(
        tester,
        find.byKey(ValueKey('history_visit_${joined.ticketId}')),
      );
      expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
      expect(find.text(en.ticketStatusMissed), findsOneWidget);

      backend.recall(joined.ticketId);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('history_recall_banner_${joined.ticketId}')),
        findsOneWidget,
      );

      backend.startServing(joined.queueId);
      await tester.pumpAndSettle();
      expect(find.text(en.ticketStatusMissed), findsNothing);
      expect(find.text(en.historyOpenLiveTicket), findsOneWidget);

      // (2) Deep-link to a pre-session Missed visit on page 2, then recall.
      await tester.pumpWidget(const SizedBox.shrink());
      final backend2 = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend2.close);
      final base2 = FakeCustomerTicketRepository(
        backend: backend2,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final missed = backend2.joinQueue('c1', 'Nour', FakeBackend.primaryCode);
      backend2.callNext(missed.queueId);
      backend2.skip(missed.queueId);
      for (var i = 0; i < 20; i++) {
        clock.time = clock.time.add(const Duration(minutes: 2));
        final t = backend2.joinQueue('c1', 'Nour', FakeBackend.longNameCode);
        backend2.callNext(t.queueId);
        backend2.startServing(t.queueId);
        backend2.complete(t.queueId);
      }

      final pagedBase2 = _PagedHistoryRepository(base2);
      await pumpRepository(
        tester,
        pagedBase2,
        clock: clock,
        initialLocation: AppRoutes.customerHistoryVisit(missed.ticketId),
      );
      expect(find.text(en.ticketStatusMissed), findsOneWidget);
      final callsBeforeRecall = pagedBase2.calls;

      backend2.recall(missed.ticketId);
      await tester.pumpAndSettle();
      expect(find.text(en.ticketStatusMissed), findsNothing);
      expect(
        find.byKey(ValueKey('history_recall_banner_${missed.ticketId}')),
        findsOneWidget,
      );

      // Subsequent rebuilds while still called keep the recall banner without
      // re-running visitDetailLookupProvider.
      final other = backend2.joinQueue('c1', 'Nour', FakeBackend.longNameCode);
      backend2.callNext(other.queueId);
      await tester.pumpAndSettle();
      expect(find.text(en.ticketStatusMissed), findsNothing);
      expect(
        find.byKey(ValueKey('history_recall_banner_${missed.ticketId}')),
        findsOneWidget,
      );
      expect(pagedBase2.calls, callsBeforeRecall);
    },
  );

  testWidgets(
    'AIR-113-002 session.endings wins over a stale activeTickets snapshot',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock, seedHistory: false);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: 'c1',
        displayLabel: () => 'Nour',
      );
      final calledTicket = _visit(
        't_race',
        number: 'A-301',
        status: TicketStatus.called,
        finalizedAt: now.subtract(const Duration(minutes: 2)),
      );
      final completedTicket = _visit(
        't_race',
        number: 'A-301',
        status: TicketStatus.completed,
        finalizedAt: now.subtract(const Duration(minutes: 1)),
        waitSeconds: 120,
      );
      final repo = SnapshotRepository(
        base,
        tickets: CustomerTicketSnapshot.server(
          [calledTicket],
          [(ticket: completedTicket, canceledByClosure: false)],
        ),
        projection: LiveSnapshot.server(projectionFor(calledTicket)),
      );
      addTearDown(repo.close);

      await pumpRepository(
        tester,
        repo,
        clock: clock,
        initialLocation: AppRoutes.customerHistory,
      );
      expect(
        find.byKey(const ValueKey('history_visit_t_race')),
        findsOneWidget,
      );
      expect(find.text(en.historyRecallBannerTitle), findsNothing);
    },
  );

  testWidgets(
    'AIR-113-003 next-page unauthenticated error shows SessionExpiredState',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final base = FakeCustomerTicketRepository(
        backend: backend,
        customerUid: FakeBackend.demoCustomerUid,
        displayLabel: () => 'Demo customer',
      );
      final repo = _PagedHistoryRepository(base)
        ..failOnCall = 2
        ..failure = const ApiFailure(errorCode: 'unauthenticated');
      final auth = _demoAuth(clock);
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        customerRepository: repo,
        initialLocation: AppRoutes.customerHistory,
      );
      final historyScrollable = find.descendant(
        of: find.byKey(const Key('history_list')),
        matching: find.byType(Scrollable),
      );
      final pos = tester.state<ScrollableState>(historyScrollable).position;
      for (var i = 0; i < 15; i++) {
        pos.jumpTo(pos.maxScrollExtent);
        await tester.pumpAndSettle();
        if (find.text(en.ticketSessionExpiredTitle).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.text(en.ticketSessionExpiredTitle), findsOneWidget);
      expect(find.text(en.historyLoadMoreFailed), findsNothing);
    },
  );

  testWidgets(
    'AIR-113-004 VisitDetailScreen PassSurface does not paint unclipped Ink',
    (tester) async {
      final now = DateTime.utc(2026, 12, 20, 12);
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final auth = _demoAuth(clock);
      addTearDown(auth.dispose);

      await pumpDawrApp(
        tester,
        clock: clock,
        authRepository: auth,
        initialLocation: AppRoutes.customerHistoryVisit('demo_tkt_0001'),
      );
      expect(
        find.descendant(
          of: find.byType(PassSurface),
          matching: find.byType(Ink),
        ),
        findsNothing,
      );
    },
  );

  testWidgets('24-hour review boundary flips eligible to window closed', (
    tester,
  ) async {
    final completedAt = DateTime.utc(2026, 12, 20, 12);
    final clock = FixedClock(completedAt.add(const Duration(hours: 24)));
    final backend = FakeBackend(clock: clock, seedHistory: false);
    addTearDown(backend.close);
    final base = FakeCustomerTicketRepository(
      backend: backend,
      customerUid: 'c1',
      displayLabel: () => 'Nour',
    );
    final repo = _PagedHistoryRepository(base)
      ..pageOverride = (_, _) => TicketHistoryPage(
        hasMore: false,
        nextCursor: const _FakeCursor('unused'),
        items: [
          _visit(
            'boundary',
            number: 'A-200',
            status: TicketStatus.completed,
            finalizedAt: completedAt,
            waitSeconds: 180,
          ),
        ],
      );

    await pumpRepository(
      tester,
      repo,
      clock: clock,
      initialLocation: AppRoutes.customerHistory,
    );
    expect(find.text(en.historyReviewEligible), findsOneWidget);

    // Move clock 1 second past the 24-hour window and rebuild by reopening.
    clock.time = completedAt.add(const Duration(hours: 24, seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpRepository(
      tester,
      repo,
      clock: clock,
      initialLocation: AppRoutes.customerHistory,
    );
    expect(find.text(en.historyReviewWindowClosed), findsOneWidget);
  });

  eachVariant('History and visit detail stay accessible', (tester, look) async {
    final now = DateTime.utc(2026, 12, 20, 12);
    final clock = FixedClock(now);
    final backend = FakeBackend(clock: clock);
    addTearDown(backend.close);
    final auth = FakeAuthRepository(
      clock: clock,
      initialUser: AuthUser(uid: FakeBackend.demoCustomerUid, lastAuthAt: now),
      initialProfile: UserAccount(
        uid: FakeBackend.demoCustomerUid,
        role: AccountRole.customer,
        displayName: 'Demo customer',
        language: look.language,
        orgId: null,
        memberRole: null,
        assignedQueueIds: const [],
        hasFcmToken: false,
        createdAt: now,
        updatedAt: now,
      ),
    );
    addTearDown(auth.dispose);
    final messages = lookupAppLocalizations(Locale(look.language));

    await pumpDawrApp(
      tester,
      clock: clock,
      authRepository: auth,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      initialLocation: AppRoutes.customerHistory,
    );

    await expectAccessible(
      tester,
      look,
      find.byKey(const Key('history_screen')),
    );
    expect(find.text(messages.historySubtitle), findsOneWidget);
    // Settled History list emits no redundant live-region announcements.
    expect(
      find.semantics.byPredicate((node) => node.flagsCollection.isLiveRegion),
      findsNothing,
    );

    // Open the first visit detail screen and verify accessibility too.
    await tapVisible(
      tester,
      find.byKey(const Key('history_visit_demo_tkt_0001')),
    );
    await expectAccessible(
      tester,
      look,
      find.byKey(const Key('visit_detail_screen')),
    );
    expect(find.text(messages.historyDetailTitle), findsOneWidget);
    expect(
      find.semantics.byPredicate((node) => node.flagsCollection.isLiveRegion),
      findsNothing,
    );
  });
}
