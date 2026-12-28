import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

void main() {
  final base = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository staffAuth({required String language}) =>
      FakeAuthRepository(
        clock: FixedClock(base),
        initialUser: AuthUser(
          uid: FakeBackend.demoStaffUid,
          email: 'staff@example.com',
          emailVerified: true,
          lastAuthAt: base,
        ),
        initialProfile: UserAccount(
          uid: FakeBackend.demoStaffUid,
          role: AccountRole.serviceProvider,
          displayName: 'Nour Hassan',
          language: language,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [FakeBackend.primaryQueueId],
          hasFcmToken: false,
          createdAt: base,
          updatedAt: base,
        ),
      );

  CallerIdentity adminCaller([String orgId = FakeBackend.primaryOrgId]) =>
      CallerIdentity(
        uid: 'admin_$orgId',
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        emailVerified: true,
        lastAuthAt: base,
      );

  Future<void> scrollTo(WidgetTester tester, Key key) async {
    final finder = find.byKey(key);
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
  }

  eachScreenVariant(
    'Start, Pause, Close choice, Cancel confirm and Receipt sheets pass layout, contrast, target and reduced-motion checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(base));
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      await look.pump(
        tester,
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );

      // Pause confirmation sheet.
      await scrollTo(tester, const Key('staff_action_pause'));
      await look.tap(tester, m.staffActionPause, settles: true);
      await look.expectSound(
        tester,
        shows: [m.sessionPauseConfirmTitle, m.sessionPauseConfirmBody],
      );
      await look.tap(tester, m.staffSheetCancel, settles: true);

      // Close empty sheet.
      await scrollTo(tester, const Key('staff_action_close'));
      await look.tap(tester, m.staffActionCloseQueue, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.sessionCloseEmptyTitle,
          m.sessionCloseEmptyBody,
          m.sessionCloseNowAction,
        ],
      );
      await look.tap(tester, m.sessionCloseNowAction, settles: true);

      // Start new session sheet on Closed queue.
      await look.tap(tester, m.staffActionStartSession, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.sessionStartConfirmTitle,
          m.sessionStartConfirmBody(format.identifier('A-001')),
        ],
      );
      await look.tap(tester, m.sessionStartConfirmAction, settles: true);

      // Add a walk-in and an app Ticket, call the walk-in -> test Close
      // choice, Cancel confirm, and Receipt with a Called row for contrast.
      backend.addWalkInTicket(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000601',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Mona Walk-in',
      );
      backend.joinQueue('cust_app_s', 'Omar App', FakeBackend.primaryCode);
      backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000609',
      );
      await tester.pumpAndSettle();

      await scrollTo(tester, const Key('staff_action_close'));
      await look.tap(tester, m.staffActionCloseQueue, settles: true);
      await look.expectSound(
        tester,
        shows: [m.staffCloseDrainTitle, m.staffCloseCancelTitle],
      );
      await look.tap(tester, m.staffCloseCancelTitle, settles: true);
      await look.tap(tester, m.sessionCloseContinueCancel, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.sessionCancelConfirmTitle,
          m.sessionCancelListHeading,
          format.identifier('A-001'),
          format.identifier('A-002'),
          'Mona Walk-in',
        ],
      );

      await look.tap(
        tester,
        m.sessionCancelConfirmAction(2, format.count(2)),
        settles: true,
      );
      await look.expectSound(
        tester,
        shows: [
          m.sessionCancelReceiptTitle,
          m.sessionCancelReceiptCount(2, format.count(2)),
          m.sessionCancelReceiptWalkInsHeading,
          'Mona Walk-in',
        ],
      );
      await look.tap(tester, m.sessionCancelReceiptDone, settles: true);
    },
  );

  eachScreenVariant(
    'Draining desk progress and blocked Close sheet pass accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(base));
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      final t1 = backend.addWalkInTicket(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000602',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Guest',
      );
      backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000603',
      );
      backend.advanceTicket(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.startServing,
        ticketId: t1.ticketId,
      );
      backend.transitionQueueStatus(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeDrain,
      );
      await look.pump(
        tester,
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      // Both QueueStatusRibbon (Draining) and TicketStatusBadge (Serving,
      // merged into the active Ticket semantics node) mount together as live
      // regions on this initial desk snapshot.
      final initialLiveLabels = [
        for (final node
            in find.semantics
                .byPredicate((node) => node.flagsCollection.isLiveRegion)
                .evaluate())
          node.label,
      ];
      expect(initialLiveLabels, contains(m.queueStatusDraining));
      if (look.textScale == 1) {
        expect(
          initialLiveLabels.any(
            (label) => label.contains(m.ticketStatusServing),
          ),
          isTrue,
        );
        expect(initialLiveLabels, hasLength(2));
      } else {
        // At 2x text scale the active Ticket card starts below the fold.
        expect(initialLiveLabels, [m.queueStatusDraining]);
      }
      await scrollTo(tester, const Key('desk_drain_progress'));
      await look.expectSound(
        tester,
        shows: [m.deskDrainingRemaining(1, format.count(1))],
        // Both live regions mounted on the initial desk snapshot above.
        announces: null,
      );
      await scrollTo(tester, const Key('staff_action_close'));
      await look.tap(tester, m.deskSessionCloseAndCancel, settles: true);
      await look.expectSound(
        tester,
        shows: [m.sessionCloseCancelBlockedWhileDraining],
      );
    },
  );

  for (final language in ['en', 'ar']) {
    for (final (label, orgId, queueId, expectedOrg) in [
      (
        'long venue name',
        'org_registrar',
        'que_registrar',
        language == 'ar'
            ? 'الإدارة المركزية لشؤون التعليم والطلاب للمعاهد والبرامج الدولية'
            : 'Central Office for Student Affairs, International Programs and Institutes',
      ),
      ('single-language venue name', 'org_clinic', 'que_clinic', 'عيادة النيل'),
    ]) {
      testWidgets('session sheets handle $label at 2x text ($language)', (
        tester,
      ) async {
        final look = ScreenLook(language, Brightness.light, 2);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(base));
        final auth = FakeAuthRepository(
          clock: FixedClock(base),
          initialUser: AuthUser(
            uid: 'admin_$orgId',
            email: 'admin@$orgId.example.com',
            emailVerified: true,
            lastAuthAt: base,
          ),
          initialProfile: UserAccount(
            uid: 'admin_$orgId',
            role: AccountRole.serviceProvider,
            displayName: 'Admin',
            language: language,
            orgId: orgId,
            memberRole: MemberRole.admin,
            assignedQueueIds: const [],
            hasFcmToken: false,
            createdAt: base,
            updatedAt: base,
          ),
        );
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          textScale: 2,
          backend: backend,
          authRepository: auth,
          initialLocation: AppRoutes.adminQueueDesk(queueId),
        );
        await look.expectSound(
          tester,
          shows: [expectedOrg],
          announces: look.messages.queueStatusOpen,
        );
        await scrollTo(tester, const Key('staff_action_close'));
        await look.tap(tester, look.messages.staffActionCloseQueue);
        await look.expectSound(
          tester,
          shows: [look.messages.sessionCloseEmptyTitle],
        );
      });
    }

    testWidgets('session sheets fit tablet width cleanly ($language)', (
      tester,
    ) async {
      final look = ScreenLook(language, Brightness.dark, 1);
      addTearDown(look.connectivity.close);
      final backend = FakeBackend(clock: FixedClock(base));
      backend.addWalkInTicket(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000604',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Tablet Guest',
      );
      await pumpDawrApp(
        tester,
        locales: [Locale(language)],
        brightness: Brightness.dark,
        viewport: const Size(1024, 768),
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(language: language),
      );
      await scrollTo(tester, const Key('staff_action_close'));
      await look.tap(tester, look.messages.staffActionCloseQueue);
      await look.tap(tester, look.messages.staffCloseCancelTitle);
      await look.tap(tester, look.messages.sessionCloseContinueCancel);
      await look.expectSound(
        tester,
        shows: [look.messages.sessionCancelConfirmTitle, 'Tablet Guest'],
      );
    });
  }
}
