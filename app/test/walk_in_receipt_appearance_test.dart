import 'dart:ui' show SemanticsRole;

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/queue_ops/data/fake_queue_ops_repository.dart';
import 'package:dawr/features/queue_ops/queue_ops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

final class _UnconfirmedOnceQueueOpsRepository implements QueueOpsRepository {
  _UnconfirmedOnceQueueOpsRepository(this._inner);

  final QueueOpsRepository _inner;
  bool _failNext = true;

  @override
  Future<Ticket> addWalkInTicket({
    required String requestId,
    required String orgId,
    required String queueId,
    String? walkInLabel,
  }) async {
    final ticket = await _inner.addWalkInTicket(
      requestId: requestId,
      orgId: orgId,
      queueId: queueId,
      walkInLabel: walkInLabel,
    );
    if (_failNext) {
      _failNext = false;
      throw const ApiFailure(errorCode: 'internal_error');
    }
    return ticket;
  }

  @override
  Future<AdvanceTicketResult> advanceTicket({
    required String orgId,
    required String queueId,
    required AdvanceAction action,
    String? requestId,
    String? ticketId,
  }) => _inner.advanceTicket(
    orgId: orgId,
    queueId: queueId,
    action: action,
    requestId: requestId,
    ticketId: ticketId,
  );

  @override
  Future<QueueTransitionResult> transitionQueueStatus({
    required String orgId,
    required String queueId,
    required QueueTransitionAction action,
  }) => _inner.transitionQueueStatus(
    orgId: orgId,
    queueId: queueId,
    action: action,
  );

  @override
  Stream<LiveSnapshot<PublicQueueProjection>> watchPublicQueueProjection(
    String queueId,
  ) => _inner.watchPublicQueueProjection(queueId);

  @override
  Stream<LiveSnapshot<List<Ticket>>> watchActiveSessionTickets({
    required String orgId,
    required String queueId,
    required String sessionId,
    required Set<TicketStatus> statuses,
  }) => _inner.watchActiveSessionTickets(
    orgId: orgId,
    queueId: queueId,
    sessionId: sessionId,
    statuses: statuses,
  );
}

void main() {
  final base = DateTime.utc(2026, 12, 20, 12);

  CallerIdentity adminCaller(String orgId) => CallerIdentity(
    uid: 'admin_$orgId',
    role: CallerRole.serviceProvider,
    displayName: 'Admin',
    emailVerified: true,
    lastAuthAt: base,
  );

  FakeAuthRepository staffAuth(String language) => FakeAuthRepository(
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

  eachScreenVariant(
    'walk-in sheet meets layout, contrast, target and announcement checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(base));
      backend.joinQueue('c1', 'Mona', FakeBackend.primaryCode);
      await look.pump(
        tester,
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(look.language),
      );
      final m = look.messages;
      final f = PaperPassFormat(look.language);

      await look.tap(tester, m.staffActionAddWalkIn);
      await look.expectSound(
        tester,
        shows: [
          m.staffWalkInTitle,
          m.walkInWaitingCount(f.count(1)),
          m.walkInCapacityLimited(f.count(1), f.count(100)),
          m.staffWalkInSubmit,
        ],
        announces: '',
      );

      // Issuing transitions smoothly into the settled receipt under reduced motion.
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Hassan',
      );
      await look.tap(tester, m.staffWalkInSubmit, settles: true);
      final number = f.identifier('A-002');
      await look.expectSound(
        tester,
        shows: [
          m.walkInReceiptTitle,
          number,
          m.walkInReceiptLabel('Hassan'),
          m.walkInReceiptReadAloud,
          m.walkInReceiptHint,
          m.walkInReceiptDone,
        ],
        announces: m.staffWalkInAdded(number),
      );
    },
  );

  eachScreenVariant(
    'full walk-in sheet announces reason once and meets checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(base));
      backend.updateQueueConfig(
        adminCaller(FakeBackend.primaryOrgId),
        orgId: FakeBackend.primaryOrgId,
        queueId: FakeBackend.primaryQueueId,
        capacityCap: const FieldPatch.set(10),
      );
      for (var i = 0; i < 10; i++) {
        backend.joinQueue('c$i', 'Guest $i', FakeBackend.primaryCode);
      }
      await look.pump(
        tester,
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(look.language),
      );
      final m = look.messages;
      final f = PaperPassFormat(look.language);

      await look.tap(tester, m.staffActionAddWalkIn);
      await look.expectSound(
        tester,
        shows: [
          m.staffWalkInTitle,
          m.walkInBlockedFull(f.count(10), f.count(10)),
          m.staffWalkInSubmit,
        ],
        announces: m.walkInBlockedFull(f.count(10), f.count(10)),
      );
    },
  );

  eachScreenVariant(
    'unconfirmed walk-in sheet shows Try again clearly across variants',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(base));
      final repo = _UnconfirmedOnceQueueOpsRepository(
        FakeQueueOpsRepository(
          backend: backend,
          caller: CallerIdentity(
            uid: FakeBackend.demoStaffUid,
            role: CallerRole.serviceProvider,
            displayName: 'Nour Hassan',
            emailVerified: true,
            lastAuthAt: base,
          ),
        ),
      );
      await pumpDawrApp(
        tester,
        clock: FixedClock(base),
        backend: backend,
        authRepository: staffAuth(look.language),
        connectivity: look.connectivity,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        queueOpsRepositoryFor: (_) => repo,
      );
      final m = look.messages;

      await look.tap(tester, m.staffActionAddWalkIn);
      await tester.enterText(
        find.byKey(const Key('staff_walkin_label')),
        'Omar',
      );
      await look.tap(tester, m.staffWalkInSubmit);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.role == SemanticsRole.alert,
        ),
        findsOneWidget,
      );
      await look.expectSound(
        tester,
        shows: [m.walkInUnconfirmedMessage, m.deskActionTryAgain],
        // TextField maxLength counter creates its own polite liveRegion after input;
        // the unconfirmed error uses SemanticsRole.alert checked above.
        announces: null,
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
      testWidgets(
        'walk-in sheet and receipt handle $label at 2x text ($language)',
        (tester) async {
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
          final m = look.messages;
          expect(find.text(expectedOrg), findsOneWidget);
          await look.tap(tester, m.staffActionAddWalkIn);
          await look.expectSound(
            tester,
            shows: [m.staffWalkInTitle, m.staffWalkInSubmit],
            announces: '',
          );
          await look.tap(tester, m.staffWalkInSubmit, settles: true);
          await look.expectSound(
            tester,
            shows: [m.walkInReceiptTitle, m.walkInReceiptDone],
            announces: null,
          );
        },
      );
    }

    testWidgets(
      'walk-in sheet and receipt fit tablet width with numbers past 999 ($language)',
      (tester) async {
        final look = ScreenLook(language, Brightness.dark, 1);
        addTearDown(look.connectivity.close);
        final backend = FakeBackend(clock: FixedClock(base));
        backend.updateQueueConfig(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          capacityCap: const FieldPatch.set(null),
        );
        for (var i = 0; i < 999; i++) {
          backend.addWalkInTicket(
            adminCaller(FakeBackend.primaryOrgId),
            requestId:
                '00000000-0000-4000-8000-${(i + 1).toString().padLeft(12, '0')}',
            orgId: FakeBackend.primaryOrgId,
            queueId: FakeBackend.primaryQueueId,
          );
        }
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          brightness: Brightness.dark,
          viewport: const Size(1024, 768),
          clock: FixedClock(base),
          backend: backend,
          authRepository: staffAuth(language),
        );
        final m = look.messages;
        final f = PaperPassFormat(language);
        final number = f.identifier('A-1000');

        await look.tap(tester, m.staffActionAddWalkIn);
        await look.expectSound(
          tester,
          shows: [m.walkInCapacityUnlimited, m.staffWalkInSubmit],
          announces: '',
        );
        await look.tap(tester, m.staffWalkInSubmit, settles: true);
        await look.expectSound(
          tester,
          shows: [m.walkInReceiptTitle, number, m.walkInReceiptDone],
          announces: m.staffWalkInAdded(number),
        );
      },
    );
  }
}
