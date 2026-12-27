import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  FakeAuthRepository adminAuth({
    required String language,
    String uid = FakeBackend.primaryAdminUid,
    String orgId = FakeBackend.primaryOrgId,
  }) => FakeAuthRepository(
    clock: FixedClock(now),
    initialUser: AuthUser(
      uid: uid,
      email: '$uid@example.com',
      emailVerified: true,
      lastAuthAt: now,
    ),
    initialProfile: UserAccount(
      uid: uid,
      role: AccountRole.serviceProvider,
      displayName: 'Tariq Admin',
      language: language,
      orgId: orgId,
      memberRole: MemberRole.admin,
      assignedQueueIds: const [],
      hasFcmToken: false,
      createdAt: now,
      updatedAt: now,
    ),
  );

  eachScreenVariant(
    'Team roster, revoke sheet, invite form, and result meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await look.pump(tester, backend: backend, authRepository: auth);
      await look.tap(tester, m.navAdminTeam, settles: true);
      await look.expectSound(
        tester,
        shows: [m.navAdminTeam, m.teamInviteAction],
      );

      // Open revoke confirmation sheet -> check accessibility.
      await look.tap(tester, m.teamRevokeAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.teamRevokeConfirmTitle, m.teamRevokeConfirmAction],
      );
      await look.tap(tester, m.teamRevokeKeepAction, settles: true);

      // Open invite staff screen -> select queue -> create code-only invite.
      await look.tap(tester, m.teamInviteAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.inviteStaffTitle,
          m.inviteStaffQueuesHeading,
          m.inviteStaffSubmitAction,
        ],
      );

      final firstQueue = find.byKey(
        const Key('invite_queue_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(firstQueue);
      await tester.pumpAndSettle();
      await tester.tap(firstQueue);
      await tester.pumpAndSettle();

      await look.tap(tester, m.inviteStaffSubmitAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.inviteStaffResultTitle,
          m.inviteStaffResultCodeLabel,
          m.inviteStaffResultCodeReady,
          m.inviteStaffCopyCodeAction,
          m.inviteStaffShareAction,
        ],
        announces: m.inviteStaffResultCodeReady,
      );
    },
  );

  eachScreenVariant(
    'email failed invite result announces once and meets accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      backend.inviteEmail.outcome = InviteEmailOutcome.failed;
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        connectivity: look.connectivity,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        initialLocation: AppRoutes.adminTeamInvite,
      );

      final firstQueue = find.byKey(
        const Key('invite_queue_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(firstQueue);
      await tester.pumpAndSettle();
      await tester.tap(firstQueue);
      await tester.pumpAndSettle();

      await look.tap(tester, m.inviteStaffDeliveryEmail, settles: true);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('invite_email_field')),
          matching: find.byType(TextField),
        ),
        'mona@example.com',
      );
      await tester.pumpAndSettle();

      await look.tap(tester, m.inviteStaffSubmitAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.inviteStaffResultEmailFailed,
          m.inviteStaffCopyCodeAction,
          m.inviteStaffShareAction,
        ],
        announces: m.inviteStaffResultEmailFailed,
      );
    },
  );

  eachScreenVariant(
    'email sent invite result announces once and meets accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      backend.inviteEmail.outcome = InviteEmailOutcome.sent;
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        connectivity: look.connectivity,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        initialLocation: AppRoutes.adminTeamInvite,
      );

      final firstQueue = find.byKey(
        const Key('invite_queue_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(firstQueue);
      await tester.pumpAndSettle();
      await tester.tap(firstQueue);
      await tester.pumpAndSettle();

      await look.tap(tester, m.inviteStaffDeliveryEmail, settles: true);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('invite_email_field')),
          matching: find.byType(TextField),
        ),
        'mona@example.com',
      );
      await tester.pumpAndSettle();

      await look.tap(tester, m.inviteStaffSubmitAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.inviteStaffResultEmailSent,
          m.inviteStaffCopyCodeAction,
          m.inviteStaffShareAction,
        ],
        announces: m.inviteStaffResultEmailSent,
      );
    },
  );

  testWidgets(
    'long and single-language venue name on tablet width in Arabic dark 2x meets accessibility checks',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final caller = CallerIdentity(
        uid: 'long_admin',
        role: CallerRole.serviceProvider,
        displayName: 'Admin',
        emailVerified: true,
        lastAuthAt: now,
      );
      final longOrg = backend.createOrganization(
        caller,
        requestId: '00000000-0000-4000-8000-000000000099',
        nameEn: 'Alexandria Metropolitan Specialized Outpatient Medical Center',
        nameAr: null,
        category: OrganizationCategory.clinic,
      );
      backend.createQueue(
        caller,
        requestId: '00000000-0000-4000-8000-000000000100',
        orgId: longOrg.orgId,
        nameEn: 'General Reception and Rapid Patient Triage Window',
        nameAr: null,
        prefix: 'A',
      );
      final auth = adminAuth(
        language: 'ar',
        uid: 'long_admin',
        orgId: longOrg.orgId,
      );

      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminTeam,
      );

      expect(find.byKey(const Key('admin_team_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminTeamInvite,
      );

      expect(find.byKey(const Key('invite_staff_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );
}
