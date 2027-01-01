@Timeout(Duration(minutes: 6))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/callable_client.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/analytics/data/firebase_analytics_repository.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/customer_ticket/data/firebase_customer_ticket_repository.dart';
import 'package:dawr/features/customer_ticket/domain/customer_ticket_repository.dart';
import 'package:dawr/features/organization/data/firebase_organization_repository.dart';
import 'package:dawr/features/queue_ops/data/firebase_queue_ops_repository.dart';
import 'package:dawr/features/reviews/reviews.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:dawr/routing/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/emulator_analytics_review_target.dart';
import 'support/emulator_auth_target.dart';
import 'support/emulator_customer_ticket_target.dart';
import 'support/emulator_organization_target.dart';
import 'support/emulator_queue_ops_target.dart';
import 'support/provider_fixture.dart';

const _runEmulatorTests = bool.fromEnvironment('DAWR_RUN_EMULATOR_TESTS');

/// Full-stack end-to-end verification driving the real `DawrApp` widget tree
/// (routing, role guards, OfflineGuard, TurnAlertEngine, Arabic RTL & English
/// LTR l10n) backed by the production `Firebase*Repository.fromGateways(...)`
/// implementations talking to the local Firebase Emulator Suite (`Auth: 9099`,
/// `Firestore: 8080` with live Access Rules and 16 composite indexes, and
/// `Functions: 5001` in `europe-west3`).
///
/// Host Dart VM tests substitute the Android-only FlutterFire plugin channel
/// with the repository `fromGateways(...)` Emulator REST gateways. Native
/// Android plugin verification requires an Android device/emulator.
///
/// Run via:
/// `npx firebase-tools emulators:exec --config firebase.json --project demo-dawr --only auth,firestore,functions "flutter test --dart-define=DAWR_RUN_EMULATOR_TESTS=true test/full_stack_emulator_e2e_test.dart"`
void main() {
  if (!_runEmulatorTests) {
    test(
      'skipped without DAWR_RUN_EMULATOR_TESTS=true',
      () {},
      skip: 'Run inside firebase emulators:exec with DAWR_RUN_EMULATOR_TESTS=true',
    );
    return;
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides? savedHttpOverrides;
  setUpAll(() {
    // TestWidgetsFlutterBinding installs a mock HttpOverrides that turns all
    // HTTP requests into status 400. Restore real dart:io sockets so this
    // emulator-only file can talk to localhost Auth/Firestore/Functions.
    savedHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDownAll(() {
    HttpOverrides.global = savedHttpOverrides;
  });

  late EmulatorAdminHelper adminHelper;
  final disposers = <Future<void> Function()>[];
  var reqCounter = 419000;

  String nextReq() => requestId(reqCounter++);

  setUp(() async {
    adminHelper = EmulatorAdminHelper();
    await adminHelper.resetAll();
  });

  tearDown(() async {
    for (final dispose in disposers.reversed) {
      await dispose();
    }
    disposers.clear();
    adminHelper.dispose();
  });

  _E2EActor createActor({bool Function()? isOffline}) {
    final client = EmulatorSessionClient();
    final google = EmulatorGoogleSignInAdapter();
    final refreshSignals = StreamController<void>.broadcast();
    final callable = DawrCallableClient.fromInvoker(
      client.invokeCallable,
      isOffline: isOffline,
    );
    final auth = FirebaseAuthRepository.fromGateways(
      auth: client,
      profiles: client.createProfileGateway(),
      callableClient: callable,
      googleSignIn: google,
      isOffline: isOffline,
    );
    final orgReads = EmulatorOrganizationReadGateway(
      client,
      refreshSignals: refreshSignals.stream,
    );
    final org = FirebaseOrganizationRepository.fromGateways(
      reads: orgReads,
      callableClient: callable,
      currentUid: () => client.currentUser?.uid,
    );
    final opsReads = EmulatorQueueOpsReadGateway(
      client,
      refreshSignals: refreshSignals.stream,
    );
    final ops = FirebaseQueueOpsRepository.fromGateways(
      reads: opsReads,
      callableClient: callable,
      currentUid: () => client.currentUser?.uid,
    );
    final ticketReads = EmulatorCustomerTicketReadGateway(
      client,
      refreshSignals: refreshSignals.stream,
    );
    final customer = FirebaseCustomerTicketRepository.fromGateways(
      reads: ticketReads,
      callableClient: callable,
      currentUid: () => client.currentUser?.uid,
    );
    final analytics = FirebaseAnalyticsRepository.fromGateways(
      reads: EmulatorAnalyticsReadGateway(client),
      currentUid: () => client.currentUser?.uid,
    );
    final reviews = FirebaseReviewRepository.fromGateways(
      reads: EmulatorReviewReadGateway(client),
      callableClient: callable,
      currentUid: () => client.currentUser?.uid,
    );
    disposers.add(() async {
      await auth.dispose();
      await refreshSignals.close();
      await client.dispose();
    });
    return _E2EActor(
      client: client,
      callable: callable,
      auth: auth,
      org: org,
      ops: ops,
      customer: customer,
      analytics: analytics,
      reviews: reviews,
      refresh: () {
        if (!refreshSignals.isClosed) refreshSignals.add(null);
      },
    );
  }

  Future<UserAccount> signUpAndRegister(
    _E2EActor actor, {
    required String email,
    required String password,
    required AccountRole role,
    required String displayName,
    required String language,
    bool verifyEmail = false,
  }) async {
    final before = await actor.auth.signUpWithEmail(
      email: email,
      password: password,
    );
    final reg = await actor.auth.registerUser(
      role: role,
      displayName: displayName,
      language: language,
    );
    expect(reg.requiresTokenRefresh, isTrue);
    expect(actor.client.forceRefreshCount, greaterThan(0));
    expect(await actor.client.hasRoleClaim(), isTrue);

    if (verifyEmail) {
      await actor.auth.sendEmailVerification();
      await adminHelper.verifyEmail(email);
      final refreshed = await actor.auth.refreshCurrentUser();
      expect(refreshed.emailVerified, isTrue);
      // Reloading emailVerified must not fake a newer sign-in auth_time.
      expect(refreshed.lastAuthAt, before.lastAuthAt);
    }
    return reg.user;
  }

  Future<void> seedCompletedAutoClosedTicket({
    required String orgId,
    required String queueId,
    required String sessionId,
    required String customerUid,
    required String ticketId,
    required String ticketNumber,
    required DateTime finalizedAt,
  }) async {
    final http = HttpClient();
    try {
      final url =
          '$emulatorFirestoreOrigin/v1/projects/$emulatorProjectId/databases/(default)/documents/tickets?documentId=$ticketId';
      final req = await http.postUrl(Uri.parse(url));
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer owner');
      final joinedAt = finalizedAt.subtract(const Duration(minutes: 10));
      req.write(
        jsonEncode({
          'fields': {
            'ticketId': {'stringValue': ticketId},
            'orgId': {'stringValue': orgId},
            'queueId': {'stringValue': queueId},
            'sessionId': {'stringValue': sessionId},
            'ticketNumber': {'stringValue': ticketNumber},
            'sequenceNumber': {'integerValue': '99'},
            'isWalkIn': {'booleanValue': false},
            'customerUid': {'stringValue': customerUid},
            'displayLabel': {'stringValue': 'Auto Closed Visitor'},
            'status': {'stringValue': 'completed_auto_closed'},
            'joinedAt': {'timestampValue': joinedAt.toUtc().toIso8601String()},
            'finalizedAt': {
              'timestampValue': finalizedAt.toUtc().toIso8601String(),
            },
            'reviewed': {'booleanValue': false},
            'updatedAt': {
              'timestampValue': finalizedAt.toUtc().toIso8601String(),
            },
          },
        }),
      );
      final res = await req.close();
      final body = await utf8.decoder.bind(res).join();
      expect(res.statusCode, lessThan(300), reason: body);
    } finally {
      http.close(force: true);
    }
  }

  group('Full-stack DawrApp against Firebase Emulator Suite', () {
    test('P0/P1 lifecycle: registration, org/queue/rotation, invite idempotency, join, walk-in, call/complete/skip/recall, cooldown, review, analytics, revocation, deletion', () async {
      final admin = createActor();
      final staff = createActor();
      final customer = createActor();
      final customer2 = createActor();

      // 1. Admin email registration + API-01 token refresh + verification
      await signUpAndRegister(
        admin,
        email: 'admin-e2e@example.com',
        password: 'password123',
        role: AccountRole.serviceProvider,
        displayName: 'Admin One',
        language: 'en',
        verifyEmail: true,
      );

      // Role immutability enforced server-side.
      await expectLater(
        () => admin.auth.registerUser(
          role: AccountRole.customer,
          displayName: 'Admin One',
          language: 'en',
        ),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'role_immutable',
          ),
        ),
      );

      // 2. Admin creates Organization and Queue, then rotates code.
      final org = await admin.org.createOrganization(
        requestId: nextReq(),
        nameEn: 'Cairo Clinic',
        nameAr: 'عيادة القاهرة',
        category: OrganizationCategory.clinic,
      );
      final queue = await admin.org.createQueue(
        requestId: nextReq(),
        orgId: org.orgId,
        nameEn: 'Reception',
        nameAr: 'الاستقبال',
        prefix: 'A',
        defaultServiceMinutes: 5,
        alertThreshold: 2,
        graceTimerMinutes: 2,
      );
      final oldCode = queue.fallbackCode;

      final rotated = await admin.org.regenerateQueueCode(
        orgId: org.orgId,
        queueId: queue.queueId,
      );
      expect(rotated.fallbackCode, isNot(oldCode));

      // 3. Staff invite creation with requestId reuse and redemption.
      final inviteReq = nextReq();
      final invite1 = await admin.org.createStaffInvite(
        requestId: inviteReq,
        orgId: org.orgId,
        assignedQueueIds: [queue.queueId],
      );
      final invite2 = await admin.org.createStaffInvite(
        requestId: inviteReq,
        orgId: org.orgId,
        assignedQueueIds: [queue.queueId],
      );
      expect(invite2.invite.inviteId, invite1.invite.inviteId);
      expect(invite2.invite.inviteCode, invite1.invite.inviteCode);

      await signUpAndRegister(
        staff,
        email: 'staff-e2e@example.com',
        password: 'password123',
        role: AccountRole.serviceProvider,
        displayName: 'Staff One',
        language: 'ar',
        verifyEmail: true,
      );
      final redeemed = await staff.org.redeemStaffInvite(
        invite1.invite.inviteCode,
      );
      expect(redeemed.organization.orgId, org.orgId);

      // 4. Customer registration + old code rejected + rotated code accepted.
      final customerProfile = await signUpAndRegister(
        customer,
        email: 'cust-e2e@example.com',
        password: 'password123',
        role: AccountRole.customer,
        displayName: 'Nour',
        language: 'ar',
      );
      await signUpAndRegister(
        customer2,
        email: 'cust2-e2e@example.com',
        password: 'password123',
        role: AccountRole.customer,
        displayName: 'Omar',
        language: 'en',
      );

      await expectLater(
        () => customer.customer.lookupQueue(oldCode),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'queue_code_invalid',
          ),
        ),
      );

      // Staff opens the Queue Session.
      final opened = await staff.ops.transitionQueueStatus(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: QueueTransitionAction.open,
      );
      expect(opened.status, QueueStatus.open);
      final sessionId = opened.sessionId!;

      // Customer looks up rotated code and joins atomically.
      final preview = await customer.customer.lookupQueue(rotated.fallbackCode);
      expect(preview.queueId, queue.queueId);
      final ticket1 = await customer.customer.joinQueue(rotated.fallbackCode);
      expect(ticket1.status, TicketStatus.waiting);

      final ticket2 = await customer2.customer.joinQueue(rotated.fallbackCode);

      // Staff adds a Walk-in ticket.
      final walkIn = await staff.ops.addWalkInTicket(
        requestId: nextReq(),
        orgId: org.orgId,
        queueId: queue.queueId,
        walkInLabel: 'Walk-in Guest',
      );
      expect(walkIn.isWalkIn, isTrue);

      // Staff calls next with requestId reuse (idempotent).
      final callReq = nextReq();
      final call1 = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.callNext,
        requestId: callReq,
      );
      final call2 = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.callNext,
        requestId: callReq,
      );
      expect(call2.ticket.ticketId, call1.ticket.ticketId);
      expect(call1.ticket.ticketId, ticket1.ticketId);

      // Start serving and complete ticket1 -> updates Today counts & ETA.
      final serving = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.startServing,
        ticketId: ticket1.ticketId,
      );
      expect(serving.ticket.status, TicketStatus.serving);
      final completed = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.complete,
        ticketId: ticket1.ticketId,
      );
      expect(completed.ticket.status, TicketStatus.completed);

      final today = CairoTime.dateString(DateTime.now().toUtc());
      final staffToday = await staff.analytics.queryDailyQueueStats(
        orgId: org.orgId,
        queueId: queue.queueId,
        startDateCairo: today,
        endDateCairo: today,
      );
      expect(staffToday.single.completedCount, 1);

      // Call ticket2, skip it, then P1 recall it!
      await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.callNext,
        requestId: nextReq(),
      );
      final skipped = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.skip,
        ticketId: ticket2.ticketId,
      );
      expect(skipped.ticket.status, TicketStatus.missed);

      final afterSkipStats = await staff.analytics.queryDailyQueueStats(
        orgId: org.orgId,
        queueId: queue.queueId,
        startDateCairo: today,
        endDateCairo: today,
      );
      expect(afterSkipStats.single.missedCount, 1);

      final recalled = await staff.ops.advanceTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: AdvanceAction.recall,
        ticketId: ticket2.ticketId,
      );
      expect(recalled.ticket.status, TicketStatus.called);
      expect(recalled.ticket.graceExpiresAt, isNotNull);

      final afterRecallStats = await staff.analytics.queryDailyQueueStats(
        orgId: org.orgId,
        queueId: queue.queueId,
        startDateCairo: today,
        endDateCairo: today,
      );
      expect(afterRecallStats.single.missedCount, 0);

      // Customer2 cancels own Ticket -> immediate rejoin blocked by cooldown.
      final canceled = await customer2.customer.cancelTicket(ticket2.ticketId);
      expect(canceled.ticket.status, TicketStatus.canceled);
      expect(canceled.cooldownUntil, isNotNull);
      await expectLater(
        () => customer2.customer.joinQueue(rotated.fallbackCode),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'rejoin_cooldown_active',
          ),
        ),
      );

      // Seed completed_auto_closed Ticket and verify P1 History pagination.
      await seedCompletedAutoClosedTicket(
        orgId: org.orgId,
        queueId: queue.queueId,
        sessionId: sessionId,
        customerUid: customerProfile.uid,
        ticketId: 'auto_closed_e2e_1',
        ticketNumber: 'A-099',
        finalizedAt: DateTime.now().toUtc().subtract(
          const Duration(minutes: 20),
        ),
      );
      final page1 = await customer.customer.listCustomerTicketHistory(
        pageSize: 1,
      );
      expect(page1.items, hasLength(1));
      expect(page1.hasMore, isTrue);
      expect(page1.items.single.ticketId, ticket1.ticketId);

      final page2 = await customer.customer.listCustomerTicketHistory(
        pageSize: 1,
        startAfterCursor: page1.nextCursor,
      );
      expect(page2.items, hasLength(1));
      expect(page2.items.single.status, TicketStatus.completedAutoClosed);

      // Customer submits P1 private Review on manually completed Ticket.
      final review = await customer.reviews.submitReview(
        ticketId: ticket1.ticketId,
        rating: 5,
        comment: 'Fast and polite service',
      );
      expect(review.ticketId, ticket1.ticketId);

      // Admin reads P1 multi-day Analytics & filtered private Reviews (no email).
      final sevenDaysAgo = CairoTime.dateString(
        DateTime.now().toUtc().subtract(const Duration(days: 6)),
      );
      final adminStats = await admin.analytics.queryDailyQueueStats(
        orgId: org.orgId,
        startDateCairo: sevenDaysAgo,
        endDateCairo: today,
      );
      expect(adminStats.fold<int>(0, (s, d) => s + d.completedCount), 1);

      final filteredReviews = await admin.reviews.listOrganizationReviews(
        orgId: org.orgId,
        queueId: queue.queueId,
        rating: 5,
      );
      expect(filteredReviews.items, hasLength(1));
      expect(filteredReviews.items.single.comment, 'Fast and polite service');

      // Live Staff removal immediately revokes access.
      await admin.org.removeStaffMember(
        orgId: org.orgId,
        staffUid: staff.client.currentUser!.uid,
      );
      staff.refresh();
      await expectLater(
        () => staff.ops
            .watchActiveSessionTickets(
              orgId: org.orgId,
              queueId: queue.queueId,
              sessionId: sessionId,
              statuses: {TicketStatus.waiting, TicketStatus.called},
            )
            .first,
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            isIn(['forbidden_org_access', 'unauthenticated']),
          ),
        ),
      );

      // Admin closes Queue, cannot deleteAccount while Org exists, then
      // re-authenticates and deletes Org (API-06) + Accounts (API-03).
      await admin.ops.transitionQueueStatus(
        orgId: org.orgId,
        queueId: queue.queueId,
        action: QueueTransitionAction.closeCancel,
      );
      await expectLater(
        () => admin.auth.deleteAccount(confirmPhrase: 'DELETE'),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.errorCode,
            'errorCode',
            'org_must_be_deleted',
          ),
        ),
      );

      await admin.auth.reauthenticateWithPassword(password: 'password123');
      await admin.org.deleteOrganization(
        orgId: org.orgId,
        confirmPhrase: 'DELETE',
      );
      await admin.auth.reauthenticateWithPassword(password: 'password123');
      await admin.auth.deleteAccount(confirmPhrase: 'DELETE');

      await customer.auth.reauthenticateWithPassword(password: 'password123');
      await customer.auth.deleteAccount(confirmPhrase: 'DELETE');
    });

    for (final language in ['ar', 'en']) {
      testWidgets(
        'renders live Customer Ticket, offline lock/reconnect, and auto-closed visit in $language',
        (tester) async {
          late _E2EActor admin;
          late _E2EActor customer;
          late String queueId;
          late String sessionId;
          late Ticket liveTicket;
          late String autoClosedId;
          var isOffline = false;
          final connectivity = StreamController<bool>.broadcast();
          addTearDown(connectivity.close);

          await tester.runAsync(() async {
            admin = createActor();
            customer = createActor(isOffline: () => isOffline);
            await signUpAndRegister(
              admin,
              email: 'ui-admin-$language@example.com',
              password: 'password123',
              role: AccountRole.serviceProvider,
              displayName: 'Clinic Admin',
              language: language,
              verifyEmail: true,
            );
            final org = await admin.org.createOrganization(
              requestId: nextReq(),
              nameEn: 'Nile Lab',
              nameAr: 'معمل النيل',
              category: OrganizationCategory.clinic,
            );
            final queue = await admin.org.createQueue(
              requestId: nextReq(),
              orgId: org.orgId,
              nameEn: 'Blood Test',
              nameAr: 'تحليل الدم',
              prefix: 'B',
              defaultServiceMinutes: 4,
              alertThreshold: 2,
              graceTimerMinutes: 2,
            );
            queueId = queue.queueId;
            final opened = await admin.ops.transitionQueueStatus(
              orgId: org.orgId,
              queueId: queueId,
              action: QueueTransitionAction.open,
            );
            sessionId = opened.sessionId!;

            final profile = await signUpAndRegister(
              customer,
              email: 'ui-cust-$language@example.com',
              password: 'password123',
              role: AccountRole.customer,
              displayName: language == 'ar' ? 'سارة' : 'Sara',
              language: language,
            );
            liveTicket = await customer.customer.joinQueue(queue.fallbackCode);

            autoClosedId = 'auto_closed_ui_$language';
            await seedCompletedAutoClosedTicket(
              orgId: org.orgId,
              queueId: queueId,
              sessionId: sessionId,
              customerUid: profile.uid,
              ticketId: autoClosedId,
              ticketNumber: 'B-088',
              finalizedAt: DateTime.now().toUtc().subtract(
                const Duration(minutes: 15),
              ),
            );
          });

          final messages = lookupAppLocalizations(Locale(language));
          final cacheWrapper = _ToggleOfflineCustomerRepo(
            customer.customer,
            isOffline: () => isOffline,
          );
          final connectivitySource = _StreamConnectivity(connectivity.stream);

          await pumpDawrApp(
            tester,
            locales: [Locale(language)],
            preferences: MemoryPreferences({'dawr.language': language}),
            connectivity: connectivitySource,
            authRepository: customer.auth,
            customerRepository: cacheWrapper,
            reviewRepository: customer.reviews,
            settle: false,
          );
          connectivity.add(true);

          // Wait for live Emulator auth -> profile -> active-ticket streams to
          // settle and route naturally inside DawrApp.
          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump();
            if (find.text(liveTicket.ticketNumber).evaluate().isNotEmpty) {
              break;
            }
          }

          final directionality = Directionality.of(
            tester.element(find.byType(Navigator).first),
          );
          expect(
            directionality,
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(find.text(liveTicket.ticketNumber), findsWidgets);

          final appContainer = ProviderScope.containerOf(
            tester.element(find.byType(Navigator).first),
          );
          final guardCallable = DawrCallableClient.fromInvoker(
            customer.client.invokeCallable,
            isOffline: () => appContainer.read(offlineGuardProvider).isOffline,
          );

          // Drop connectivity -> Offline banner visible, Ticket readable,
          // Leave Queue button disabled, and offlineGuardProvider blocks commands.
          isOffline = true;
          connectivity.add(false);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(find.byKey(const Key('offline_banner')), findsOneWidget);
          expect(find.text(liveTicket.ticketNumber), findsWidgets);

          final leaveFinder = find.widgetWithText(
            OutlinedButton,
            messages.ticketLeave,
          );
          if (leaveFinder.evaluate().isNotEmpty) {
            expect(
              tester.widget<OutlinedButton>(leaveFinder.first).onPressed,
              isNull,
            );
          } else {
            // If routed to the Ticket list rather than the detail view, open
            // the live Ticket first and confirm Leave Queue is disabled.
            await tester.tap(find.text(liveTicket.ticketNumber).first);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            final detailLeave = find.widgetWithText(
              OutlinedButton,
              messages.ticketLeave,
            );
            expect(detailLeave, findsOneWidget);
            expect(
              tester.widget<OutlinedButton>(detailLeave).onPressed,
              isNull,
            );
          }

          await tester.runAsync(() async {
            await expectLater(
              () => guardCallable.call(
                'cancelTicket',
                data: {'ticketId': liveTicket.ticketId},
              ),
              throwsA(
                isA<ApiFailure>().having(
                  (e) => e.errorCode,
                  'errorCode',
                  'service_unavailable',
                ),
              ),
            );
          });

          // Reconnect -> wait for live server snapshot to clear offline banner
          // and confirm Ticket remains waiting (zero replay).
          isOffline = false;
          connectivity.add(true);
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump();
            if (find.byKey(const Key('offline_banner')).evaluate().isEmpty) {
              break;
            }
          }
          expect(find.byKey(const Key('offline_banner')), findsNothing);

          await tester.runAsync(() async {
            final active = await customer.customer
                .watchCustomerActiveTickets()
                .first;
            expect(active.data.map((t) => t.ticketId), [liveTicket.ticketId]);
          });

          // Navigate to the auto-closed visit inside DawrApp and confirm
          // completed_auto_closed renders as Completed with no review CTA.
          appContainer
              .read(appRouterProvider)
              .go(AppRoutes.customerHistoryVisit(autoClosedId));
          for (var attempt = 0; attempt < 30; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump();
            if (find
                    .byKey(const Key('visit_detail_screen'))
                    .evaluate()
                    .isNotEmpty &&
                find.text('B-088').evaluate().isNotEmpty) {
              break;
            }
          }
          expect(find.byKey(const Key('visit_detail_screen')), findsOneWidget);
          expect(find.text('B-088'), findsWidgets);
          expect(
            find.byKey(const Key('leave_private_review_button')),
            findsNothing,
          );

          // Dispose the widget tree and drain HttpClient keep-alive timers
          // scheduled inside FakeAsync so Flutter's timer invariant passes.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            await admin.client.dispose();
            await customer.client.dispose();
          });
          await tester.pump(const Duration(seconds: 20));
        },
      );

      testWidgets(
        'Staff desk and Admin Analytics/Reviews render live Emulator data in $language',
        (tester) async {
          late _E2EActor admin;
          late _E2EActor staff;
          late _E2EActor customer;
          late String orgId;
          late String queueId;
          late String reviewComment;
          final adminConnectivity = StreamController<bool>.broadcast();
          final staffConnectivity = StreamController<bool>.broadcast();
          addTearDown(adminConnectivity.close);
          addTearDown(staffConnectivity.close);

          await tester.runAsync(() async {
            admin = createActor();
            staff = createActor();
            customer = createActor();

            await signUpAndRegister(
              admin,
              email: 'desk-admin-$language@example.com',
              password: 'password123',
              role: AccountRole.serviceProvider,
              displayName: 'Desk Admin',
              language: language,
              verifyEmail: true,
            );
            final org = await admin.org.createOrganization(
              requestId: nextReq(),
              nameEn: 'Delta Clinic',
              nameAr: 'عيادة الدلتا',
              category: OrganizationCategory.clinic,
            );
            orgId = org.orgId;
            final queue = await admin.org.createQueue(
              requestId: nextReq(),
              orgId: orgId,
              nameEn: 'General',
              nameAr: 'عام',
              prefix: 'C',
              defaultServiceMinutes: 5,
              alertThreshold: 2,
              graceTimerMinutes: 2,
            );
            queueId = queue.queueId;

            final invite = await admin.org.createStaffInvite(
              requestId: nextReq(),
              orgId: orgId,
              assignedQueueIds: [queueId],
            );
            await signUpAndRegister(
              staff,
              email: 'desk-staff-$language@example.com',
              password: 'password123',
              role: AccountRole.serviceProvider,
              displayName: 'Desk Staff',
              language: language,
              verifyEmail: true,
            );
            await staff.org.redeemStaffInvite(invite.invite.inviteCode);
            await staff.ops.transitionQueueStatus(
              orgId: orgId,
              queueId: queueId,
              action: QueueTransitionAction.open,
            );

            await signUpAndRegister(
              customer,
              email: 'desk-cust-$language@example.com',
              password: 'password123',
              role: AccountRole.customer,
              displayName: language == 'ar' ? 'يوسف' : 'Youssef',
              language: language,
            );
            await customer.customer.joinQueue(queue.fallbackCode);
            reviewComment = language == 'ar'
                ? 'خدمة ممتازة وسريعة'
                : 'Great and fast service';
          });

          // 1. Staff desk in DawrApp: Call next -> Start serving -> Complete
          await pumpDawrApp(
            tester,
            clock: FixedClock(DateTime.now().toUtc()),
            locales: [Locale(language)],
            preferences: MemoryPreferences({'dawr.language': language}),
            connectivity: _StreamConnectivity(staffConnectivity.stream),
            authRepository: staff.auth,
            organizationRepositoryFor: (_) => staff.org,
            queueOpsRepositoryFor: (_) => staff.ops,
            analyticsRepositoryFor: (_) => staff.analytics,
            reviewRepository: staff.reviews,
            settle: false,
          );
          staffConnectivity.add(true);

          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump(const Duration(milliseconds: 150));
            if (find
                .byKey(const Key('staff_primary_action'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }
          expect(
            Directionality.of(tester.element(find.byType(Navigator).first)),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );

          // Tap Call next, Start serving, Complete via the real Staff UI and
          // wait for each Firestore status transition to land and re-enable the
          // primary button before moving to the next step.
          const targetStatuses = [
            TicketStatus.called,
            TicketStatus.serving,
            TicketStatus.completed,
          ];
          final staffMessages = lookupAppLocalizations(Locale(language));
          final expectedButtonLabels = [
            staffMessages.staffActionCallNext,
            staffMessages.staffActionStartServing,
            staffMessages.staffActionComplete,
          ];
          for (var step = 0; step < targetStatuses.length; step++) {
            final primary = find.byKey(const Key('staff_primary_action'));
            final expectedLabel = expectedButtonLabels[step];
            for (var attempt = 0; attempt < 50; attempt++) {
              staff.refresh();
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 100)),
              );
              await tester.pump(const Duration(milliseconds: 150));
              if (find
                  .descendant(of: primary, matching: find.text(expectedLabel))
                  .evaluate()
                  .isNotEmpty) {
                break;
              }
            }
            expect(primary, findsOneWidget);
            expect(
              find.descendant(of: primary, matching: find.text(expectedLabel)),
              findsOneWidget,
            );
            await tester.ensureVisible(primary);
            await tester.pump();
            await tester.tap(primary);

            final target = targetStatuses[step];
            var reached = false;
            for (var attempt = 0; attempt < 50 && !reached; attempt++) {
              await tester.runAsync(() async {
                await Future<void>.delayed(const Duration(milliseconds: 150));
                if (target == TicketStatus.completed) {
                  final history = await customer.customer
                      .listCustomerTicketHistory();
                  reached = history.items.any((t) => t.status == target);
                } else {
                  final active = await customer.customer
                      .watchCustomerActiveTickets()
                      .first;
                  reached = active.data.any((t) => t.status == target);
                }
              });
              staff.refresh();
              await tester.pump(const Duration(milliseconds: 150));
            }
            expect(reached, isTrue, reason: 'Expected Ticket status $target');
          }

          late String completedTicketId;
          await tester.runAsync(() async {
            final history = await customer.customer.listCustomerTicketHistory();
            expect(history.items, hasLength(1));
            expect(history.items.single.status, TicketStatus.completed);
            completedTicketId = history.items.single.ticketId;

            await customer.reviews.submitReview(
              ticketId: completedTicketId,
              rating: 5,
              comment: reviewComment,
            );
          });

          // Verify Staff desk Today's served count actually displays 1 (not dash/0).
          final expectedServed = PaperPassFormat(language).count(1);
          String servedTileText() {
            final texts = tester
                .widgetList<Text>(
                  find.descendant(
                    of: find.byKey(const Key('desk_count_served')),
                    matching: find.byType(Text),
                  ),
                )
                .map((t) => t.data)
                .whereType<String>()
                .toList();
            return texts.isEmpty ? '' : texts.first;
          }

          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump(const Duration(milliseconds: 150));
            if (servedTileText() == expectedServed) break;
          }
          expect(servedTileText(), expectedServed);

          // 2. Admin Analytics & Reviews in DawrApp.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          await pumpDawrApp(
            tester,
            clock: FixedClock(DateTime.now().toUtc()),
            locales: [Locale(language)],
            preferences: MemoryPreferences({'dawr.language': language}),
            connectivity: _StreamConnectivity(adminConnectivity.stream),
            authRepository: admin.auth,
            organizationRepositoryFor: (_) => admin.org,
            queueOpsRepositoryFor: (_) => admin.ops,
            analyticsRepositoryFor: (_) => admin.analytics,
            reviewRepository: admin.reviews,
            initialLocation: AppRoutes.adminAnalytics,
            settle: false,
          );
          adminConnectivity.add(true);

          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump(const Duration(milliseconds: 150));
            if (find
                    .byKey(const Key('analytics_served_split'))
                    .evaluate()
                    .isNotEmpty &&
                find.text(expectedServed).evaluate().isNotEmpty) {
              break;
            }
          }
          expect(
            Directionality.of(tester.element(find.byType(Navigator).first)),
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(
            find.byKey(const Key('admin_analytics_screen')),
            findsOneWidget,
          );
          expect(
            find.byKey(const Key('analytics_served_split')),
            findsOneWidget,
          );
          expect(find.text(expectedServed), findsWidgets);

          final adminContainer = ProviderScope.containerOf(
            tester.element(find.byType(Navigator).first),
          );
          adminContainer.read(appRouterProvider).go(AppRoutes.adminReviews);
          for (var attempt = 0; attempt < 40; attempt++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 100)),
            );
            await tester.pump();
            if (find.text(reviewComment).evaluate().isNotEmpty) {
              break;
            }
          }
          expect(find.byKey(const Key('admin_reviews_screen')), findsOneWidget);
          expect(find.text(reviewComment), findsOneWidget);
          expect(find.text('desk-cust-$language@example.com'), findsNothing);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            await admin.client.dispose();
            await staff.client.dispose();
            await customer.client.dispose();
          });
          await tester.pump(const Duration(seconds: 20));
        },
      );
    }
  });
}

final class _E2EActor {
  const _E2EActor({
    required this.client,
    required this.callable,
    required this.auth,
    required this.org,
    required this.ops,
    required this.customer,
    required this.analytics,
    required this.reviews,
    required this.refresh,
  });

  final EmulatorSessionClient client;
  final DawrCallableClient callable;
  final FirebaseAuthRepository auth;
  final FirebaseOrganizationRepository org;
  final FirebaseQueueOpsRepository ops;
  final FirebaseCustomerTicketRepository customer;
  final FirebaseAnalyticsRepository analytics;
  final FirebaseReviewRepository reviews;
  final VoidCallback refresh;
}

final class _StreamConnectivity implements ConnectivitySource {
  const _StreamConnectivity(this._stream);

  final Stream<bool> _stream;

  @override
  Stream<bool> watchOnline() => _stream;
}

final class _ToggleOfflineCustomerRepo implements CustomerTicketRepository {
  const _ToggleOfflineCustomerRepo(this._inner, {required this.isOffline});

  final CustomerTicketRepository _inner;
  final bool Function() isOffline;

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchCustomerActiveTickets() =>
      _inner.watchCustomerActiveTickets().map(
        (snapshot) => isOffline()
            ? LiveSnapshot(
                snapshot.data,
                isFromCache: true,
                serverAttempted: true,
              )
            : snapshot,
      );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner
      .watchPublicQueueProjection(queueId)
      .map(
        (snapshot) => isOffline()
            ? LiveSnapshot(
                snapshot.data,
                isFromCache: true,
                serverAttempted: true,
              )
            : snapshot,
      );

  @override
  Future<CancelTicketResult> cancelTicket(String ticketId) =>
      _inner.cancelTicket(ticketId);

  @override
  Future<Ticket> joinQueue(String codeOrUrl) => _inner.joinQueue(codeOrUrl);

  @override
  Future<TicketHistoryPage> listCustomerTicketHistory({
    int pageSize = 20,
    TicketHistoryCursor? startAfterCursor,
  }) => _inner.listCustomerTicketHistory(
    pageSize: pageSize,
    startAfterCursor: startAfterCursor,
  );

  @override
  Future<QueuePreview> lookupQueue(String codeOrUrl) =>
      _inner.lookupQueue(codeOrUrl);

  @override
  Future<int> readAlertThreshold(String queueId) =>
      _inner.readAlertThreshold(queueId);
}
