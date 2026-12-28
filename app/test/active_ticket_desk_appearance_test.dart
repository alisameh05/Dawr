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
  final base = DateTime.utc(2026, 12, 20, 12);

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

  eachScreenVariant(
    'Called desk with Grace timer and Session card meets accessibility and layout checks',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      backend
        ..joinQueue('c1', 'Mona Hassan', FakeBackend.primaryCode)
        ..joinQueue('c2', 'Omar Khaled', FakeBackend.primaryCode)
        ..advanceTicket(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000000701',
        );
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      final format = PaperPassFormat(look.language);

      if (find.text(m.deskGraceRemainingLabel).evaluate().isEmpty) {
        await look.expectSound(
          tester,
          shows: [m.staffActionStartServing],
          announces: m.queueStatusOpen,
        );
        await tester.scrollUntilVisible(
          find.text(m.deskGraceRemainingLabel),
          120,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        await look.expectSound(
          tester,
          shows: [
            m.staffActionStartServing,
            m.deskGraceRemainingLabel,
            '03:00',
            format.identifier('A-001'),
          ],
          announces: null,
        );
      } else {
        await look.expectSound(
          tester,
          shows: [
            m.staffActionStartServing,
            m.deskGraceRemainingLabel,
            '03:00',
            format.identifier('A-001'),
          ],
          announces: m.queueStatusOpen,
        );
      }

      // Reduced motion: transitioning from Called to Serving settles immediately.
      await look.tap(tester, m.staffActionStartServing, settles: true);
      expect(find.text(m.staffActionComplete), findsOneWidget);
    },
  );

  eachScreenVariant(
    'Serving desk with 30-minute R-13 reminder banner is sound and non-blocking',
    (tester, look) async {
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      backend
        ..joinQueue('c1', 'Mona Hassan', FakeBackend.primaryCode)
        ..advanceTicket(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000000702',
        )
        ..startServing(FakeBackend.primaryQueueId);
      clock.advance(const Duration(minutes: 31));
      await look.pump(
        tester,
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: look.language),
      );
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      final reminder = m.deskServiceReminder(
        format.identifier('A-001'),
        format.count(30),
      );

      // Verify top banner + action first, then scroll to the timer section if
      // lazy ListView placed it below the fold at 2x text.
      expect(find.byKey(const Key('desk_service_reminder')), findsOneWidget);
      if (find.text(m.deskServiceElapsedLabel).evaluate().isEmpty) {
        await look.expectSound(
          tester,
          shows: [m.staffActionComplete, reminder],
          announces: null,
        );
        await tester.scrollUntilVisible(
          find.text(m.deskServiceElapsedLabel),
          120,
          scrollable: find.descendant(
            of: find.byKey(const Key('staff_desk_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        await look.expectSound(
          tester,
          shows: [m.staffActionComplete, m.deskServiceElapsedLabel, '31:00'],
          announces: null,
        );
      } else {
        await look.expectSound(
          tester,
          shows: [
            m.staffActionComplete,
            m.deskServiceElapsedLabel,
            '31:00',
            reminder,
          ],
          // Status ribbon + serving badge + R-13 reminder may announce in sequence.
          announces: null,
        );
      }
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
      testWidgets('desk handles $label at 2x text ($language)', (tester) async {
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
          shows: [expectedOrg, look.messages.staffActionCallNext],
          announces: look.messages.queueStatusOpen,
        );
      });
    }

    testWidgets('desk fits tablet width cleanly ($language)', (tester) async {
      final look = ScreenLook(language, Brightness.dark, 1);
      addTearDown(look.connectivity.close);
      final clock = _FixedMutableClock(base);
      final backend = FakeBackend(clock: clock);
      backend
        ..joinQueue('c1', 'Mona', FakeBackend.primaryCode)
        ..advanceTicket(
          adminCaller(FakeBackend.primaryOrgId),
          orgId: FakeBackend.primaryOrgId,
          queueId: FakeBackend.primaryQueueId,
          action: AdvanceAction.callNext,
          requestId: '00000000-0000-4000-8000-000000000703',
        );
      await pumpDawrApp(
        tester,
        locales: [Locale(language)],
        brightness: Brightness.dark,
        viewport: const Size(1024, 768),
        clock: clock,
        backend: backend,
        authRepository: staffAuth(language: language),
      );
      await look.expectSound(
        tester,
        shows: [
          look.messages.staffActionStartServing,
          look.messages.deskGraceRemainingLabel,
        ],
        announces: look.messages.queueStatusOpen,
      );
    });
  }
}
