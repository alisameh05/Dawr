import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 20, 12);

  CallerIdentity adminCaller([String uid = FakeBackend.primaryAdminUid]) =>
      CallerIdentity(
        uid: uid,
        role: CallerRole.serviceProvider,
        displayName: 'Tariq Admin',
        emailVerified: true,
        lastAuthAt: now,
      );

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

  FakeAuthRepository staffAuth({required String language}) =>
      FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: AuthUser(
          uid: FakeBackend.demoStaffUid,
          email: '${FakeBackend.demoStaffUid}@example.com',
          emailVerified: true,
          lastAuthAt: now,
        ),
        initialProfile: UserAccount(
          uid: FakeBackend.demoStaffUid,
          role: AccountRole.serviceProvider,
          displayName: 'Demo staff',
          language: language,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.staff,
          assignedQueueIds: const [
            FakeBackend.primaryQueueId,
            FakeBackend.secondaryQueueId,
          ],
          hasFcmToken: false,
          createdAt: now,
          updatedAt: now,
        ),
      );

  eachScreenVariant(
    'Team assign and remove sheets meet accessibility and reduced-motion checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await look.pump(tester, backend: backend, authRepository: auth);
      await look.tap(tester, m.navAdminTeam, settles: true);
      await look.expectSound(
        tester,
        shows: [m.teamEditQueuesAction, m.teamRemoveAction],
      );

      // Assign queues sheet with a live diff change.
      await look.tap(tester, m.teamEditQueuesAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.teamAssignTitle,
          m.teamAssignTagCurrent,
          m.teamAssignSaveAction,
          m.teamAssignCancelAction,
        ],
      );
      final secondaryQueue = find.byKey(
        const Key('team_assign_queue_${FakeBackend.secondaryQueueId}'),
      );
      await tester.ensureVisible(secondaryQueue);
      await tester.pumpAndSettle();
      await tester.tap(secondaryQueue);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.teamAssignTagRemoved, m.teamAssignSaveAction],
      );
      await look.tap(tester, m.teamAssignCancelAction, settles: true);

      // Remove member confirmation sheet.
      await look.tap(tester, m.teamRemoveAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.teamRemoveConfirmTitle('Demo staff'),
          m.teamRemoveConfirmAction,
          m.teamRemoveKeepAction,
        ],
      );
      await look.tap(tester, m.teamRemoveKeepAction, settles: true);

      // Member changed meanwhile -> announces once.
      await look.tap(tester, m.teamRemoveAction, settles: true);
      backend.removeStaffMember(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [m.teamMemberChangedStatus],
        announces: m.teamMemberChangedStatus,
      );
    },
  );

  eachScreenVariant(
    'removed Staff onboarding screen shows "Your access ended" with one announcement',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      addTearDown(backend.close);
      final auth = staffAuth(language: look.language);
      final m = look.messages;

      await look.pump(tester, backend: backend, authRepository: auth);
      backend.removeStaffMember(
        adminCaller(),
        orgId: FakeBackend.primaryOrgId,
        staffUid: FakeBackend.demoStaffUid,
      );
      // Let the broadcast stream deliver the removal and replace the route.
      await tester.pump();
      await tester.pump();
      final route = ModalRoute.of(
        tester.element(find.byKey(const Key('dawr_provider_onboarding'))),
      )!;
      expect(route.animation!.isCompleted, isTrue);
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.providerAccessEndedTitle,
          m.providerAccessEndedBody,
          m.createOrganizationAction,
          m.redeemInviteAction,
        ],
        announces: m.providerAccessEndedTitle,
      );
    },
  );

  for (final language in ['en', 'ar']) {
    for (final caseName in ['long name', 'single language', 'tablet']) {
      testWidgets(
        'Team assign/remove sheets handle $caseName without overflow ($language)',
        (tester) async {
          final backend = FakeBackend(clock: FixedClock(now));
          addTearDown(backend.close);
          final m = lookupAppLocalizations(Locale(language));
          if (caseName == 'long name') {
            backend.updateOrganization(
              adminCaller(),
              orgId: FakeBackend.primaryOrgId,
              nameEn: const FieldPatch.set(
                'Central Student Services and Academic Records Complex Building B',
              ),
              nameAr: const FieldPatch.set(
                'مجمع خدمات الطلاب والسجلات الأكاديمية المركزي المبنى ب الدور الثاني',
              ),
            );
          } else if (caseName == 'single language') {
            backend.updateOrganization(
              adminCaller(),
              orgId: FakeBackend.primaryOrgId,
              nameEn: const FieldPatch.set(null),
              nameAr: const FieldPatch.set('عيادة النيل التخصصية'),
            );
          }

          await pumpDawrApp(
            tester,
            backend: backend,
            authRepository: adminAuth(language: language),
            locales: [Locale(language)],
            textScale: caseName == 'tablet' ? 1.0 : 2.0,
            viewport: caseName == 'tablet'
                ? const Size(840, 1180)
                : const Size(390, 884),
            initialLocation: AppRoutes.adminTeam,
          );

          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text(m.teamEditQueuesAction));
          await tester.pumpAndSettle();
          await tester.tap(find.text(m.teamEditQueuesAction));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text(m.teamAssignCancelAction));
          await tester.pumpAndSettle();
          await tester.tap(find.text(m.teamAssignCancelAction));
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text(m.teamRemoveAction));
          await tester.pumpAndSettle();
          await tester.tap(find.text(m.teamRemoveAction));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
