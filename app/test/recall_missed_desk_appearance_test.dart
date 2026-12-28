import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

final class _FixedMutableClock implements Clock {
  _FixedMutableClock(this._now);
  DateTime _now;
  @override
  DateTime now() => _now;
  void advance(Duration by) => _now = _now.add(by);
}

void main() {
  final base = DateTime.utc(2026, 12, 20, 12, 0, 0);

  FakeAuthRepository staffAuth({
    required String language,
    String orgId = FakeBackend.primaryOrgId,
    List<String> queueIds = const [FakeBackend.primaryQueueId],
  }) => FakeAuthRepository(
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
      orgId: orgId,
      memberRole: MemberRole.staff,
      assignedQueueIds: queueIds,
      hasFcmToken: false,
      createdAt: base,
      updatedAt: base,
    ),
  );

  CallerIdentity adminCaller(String orgId) => CallerIdentity(
    uid: 'admin_$orgId',
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: base,
  );

  void seedMissed(FakeBackend backend, _FixedMutableClock clock, String orgId) {
    final queueId = orgId == FakeBackend.primaryOrgId
        ? FakeBackend.primaryQueueId
        : (orgId == 'org_registrar' ? 'que_registrar' : 'que_clinic');
    final t = backend.addWalkInTicket(
      adminCaller(orgId),
      requestId: '00000000-0000-4000-8000-000000000800',
      orgId: orgId,
      queueId: queueId,
      walkInLabel: 'Mona Hassan',
    );
    backend.advanceTicket(
      adminCaller(orgId),
      orgId: orgId,
      queueId: queueId,
      action: AdvanceAction.callNext,
      requestId: '00000000-0000-4000-8000-000000000801',
    );
    clock.advance(const Duration(minutes: 2));
    backend.advanceTicket(
      adminCaller(orgId),
      orgId: orgId,
      queueId: queueId,
      action: AdvanceAction.skip,
      ticketId: t.ticketId,
    );
  }

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        150,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> openMissedTab(
    WidgetTester tester, {
    required Finder expectVisible,
  }) async {
    await scrollTo(tester, find.byKey(const Key('desk_tab_missed')));
    await tester.tap(find.byKey(const Key('desk_tab_missed')));
    await tester.pumpAndSettle();
    await scrollTo(tester, expectVisible);
  }

  eachScreenVariant(
    'Missed tab with recallable Tickets passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      await look.expectSound(
        tester,
        shows: [m.queueStatusOpen],
        announces: m.queueStatusOpen,
      );
      await openMissedTab(
        tester,
        expectVisible: find.text(m.deskMissedHeading(format.count(1))),
      );
      expect(find.text(m.deskMissedHeading(format.count(1))), findsOneWidget);
      await scrollTo(tester, find.text(m.deskActionRecall));
      await look.expectSound(
        tester,
        shows: [
          format.identifier('A-001'),
          'Mona Hassan',
          m.deskActionRecall,
          m.staffActionCallNext,
        ],
        announces: '',
      );

      // Reduced motion: tapping Recall settles immediately and shows Called.
      await scrollTo(tester, find.text(m.deskActionRecall));
      await look.tap(tester, m.deskActionRecall, settles: true);
      expect(find.text(m.staffActionStartServing), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('staff_active_ticket')),
        -150,
        scrollable: find.descendant(
          of: find.byKey(const Key('staff_desk_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(m.ticketStatusCalled), findsWidgets);
    },
  );

  eachScreenVariant(
    'Missed tab busy reason banner passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      backend.addWalkInTicket(
        adminCaller(FakeBackend.primaryOrgId),
        requestId: '00000000-0000-4000-8000-000000000802',
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        walkInLabel: 'Omar',
      );
      backend.advanceTicket(
        adminCaller(FakeBackend.primaryOrgId),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: AdvanceAction.callNext,
        requestId: '00000000-0000-4000-8000-000000000803',
      );
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      await openMissedTab(tester, expectVisible: find.text(m.deskActionRecall));
      await look.expectSound(
        tester,
        shows: [
          m.deskRecallDisabledBusy(format.identifier('A-002')),
          m.deskActionRecall,
        ],
        announces: null,
      );
    },
  );

  eachScreenVariant(
    'Missed tab paused reason banner passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      backend.transitionQueueStatus(
        adminCaller(FakeBackend.primaryOrgId),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.pause,
      );
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      await look.expectSound(
        tester,
        shows: [m.queueStatusPaused],
        announces: m.queueStatusPaused,
      );
      await openMissedTab(tester, expectVisible: find.text(m.deskActionRecall));
      await look.expectSound(
        tester,
        shows: [m.deskRecallDisabledPaused, m.deskActionRecall],
        announces: '',
      );
    },
  );

  eachScreenVariant(
    'Missed tab closed read-only banner passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      backend.transitionQueueStatus(
        adminCaller(FakeBackend.primaryOrgId),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        action: QueueTransitionAction.closeCancel,
      );
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      await look.expectSound(
        tester,
        shows: [m.queueStatusClosed],
        announces: m.queueStatusClosed,
      );
      await openMissedTab(tester, expectVisible: find.text(m.deskActionRecall));
      await look.expectSound(
        tester,
        shows: [
          m.deskRecallDisabledClosed,
          m.deskActionRecall,
          m.staffActionStartSession,
        ],
        announces: '',
      );
    },
  );

  eachScreenVariant(
    'Missed tab offline reason banner passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      await openMissedTab(tester, expectVisible: find.text(m.deskActionRecall));
      // Keep enough vertical room for Ahem's wide square glyphs under the
      // pre-existing global OfflineBanner (60% cap) so the dock is not crushed.
      final phone = tester.view.physicalSize;
      tester.view.physicalSize = Size(phone.width, 1200);
      addTearDown(tester.view.resetPhysicalSize);
      look.connectivity.online = false;
      await tester.pumpAndSettle();
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.flagsCollection.isLiveRegion &&
              !node.flagsCollection.isHidden,
        ),
        findsOneWidget,
      );
      await scrollTo(tester, find.text(m.deskRecallDisabledOffline));
      await look.expectSound(
        tester,
        shows: [m.deskRecallDisabledOffline, m.deskOfflineActionsDisabled],
        announces: null,
      );
      await scrollTo(tester, find.text(m.deskActionRecall));
      expect(find.text(m.deskActionRecall), findsOneWidget);
    },
  );

  eachScreenVariant(
    'Missed tab empty state passes accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      await look.expectSound(
        tester,
        shows: [m.queueStatusOpen],
        announces: m.queueStatusOpen,
      );
      await openMissedTab(tester, expectVisible: find.text(m.deskNoMissed));
      await look.expectSound(
        tester,
        shows: [m.deskNoMissed, m.staffActionCallNext],
        announces: '',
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
      testWidgets('missed tab handles $label at 2x text ($language)', (
        tester,
      ) async {
        final look = ScreenLook(language, Brightness.light, 2);
        addTearDown(look.connectivity.close);
        final clock = _FixedMutableClock(base);
        final backend = FakeBackend(clock: clock);
        seedMissed(backend, clock, orgId);
        final auth = FakeAuthRepository(
          clock: clock,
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
          clock: clock,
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
        await openMissedTab(
          tester,
          expectVisible: find.text(look.messages.deskActionRecall),
        );
        await look.expectSound(
          tester,
          shows: [look.messages.deskActionRecall],
          announces: '',
        );
      });
    }

    testWidgets('missed tab fits tablet width cleanly ($language)', (
      tester,
    ) async {
      final look = ScreenLook(language, Brightness.dark, 1);
      addTearDown(look.connectivity.close);
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      seedMissed(backend, clock, FakeBackend.primaryOrgId);
      await pumpDawrApp(
        tester,
        locales: [Locale(language)],
        brightness: Brightness.dark,
        viewport: const Size(1024, 768),
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: language),
      );
      await openMissedTab(
        tester,
        expectVisible: find.text(look.messages.deskActionRecall),
      );
      await look.expectSound(
        tester,
        shows: [
          look.messages.deskActionRecall,
          look.messages.staffActionCallNext,
        ],
        announces: look.messages.queueStatusOpen,
      );
    });
  }
}
