import 'dart:async';

import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app_harness.dart';
import 'support/flaky_organization_repository.dart';
import 'support/screen_checks.dart';

void main() {
  final now = DateTime.utc(2026, 12, 27, 12);
  const password = 'CorrectPassword!1';
  const adminEmail = 'admin@example.com';

  Future<({FakeAuthRepository auth, CallerIdentity caller})> createAdminAuth({
    required FakeBackend backend,
    required FixedClock clock,
    required String language,
    Duration authAge = Duration.zero,
  }) async {
    clock.time = now.subtract(authAge);
    final auth = FakeAuthRepository(clock: clock, backend: () => backend);
    addTearDown(auth.dispose);
    await auth.signUpWithEmail(email: adminEmail, password: password);
    auth.markEmailVerified(adminEmail);
    await auth.refreshCurrentUser();
    await auth.registerUser(
      role: AccountRole.serviceProvider,
      displayName: 'Tariq Admin',
      language: language,
    );
    final uid = auth.currentUser!.uid;
    auth.updateMembership(
      uid,
      orgId: FakeBackend.primaryOrgId,
      memberRole: MemberRole.admin,
      assignedQueueIds: const [],
    );
    backend.registerMembership(
      uid: uid,
      displayName: 'Tariq Admin',
      orgId: FakeBackend.primaryOrgId,
      isAdmin: true,
    );
    clock.time = now;
    return (
      auth: auth,
      caller: CallerIdentity(
        uid: uid,
        role: CallerRole.serviceProvider,
        displayName: 'Tariq Admin',
        emailVerified: true,
        lastAuthAt: now,
      ),
    );
  }

  void applyLongSingleLanguageName(
    FakeBackend backend,
    CallerIdentity caller,
    ScreenLook look,
  ) {
    final longName = look.pick(
      en: 'Al-Salam Specialist Medical Diagnostic and Outpatient Services Center',
      ar: 'مركز السلام التخصصي للتشخيص الطبي وخدمات العيادات الخارجية',
    );
    backend.updateOrganization(
      caller,
      orgId: FakeBackend.primaryOrgId,
      nameAr: look.language == 'ar'
          ? FieldPatch.set(longName)
          : const FieldPatch.set(null),
      nameEn: look.language == 'en'
          ? FieldPatch.set(longName)
          : const FieldPatch.set(null),
    );
  }

  Future<void> openDeleteOrg(WidgetTester tester) async {
    final editBtn = find.byKey(const Key('admin_overview_edit_venue'));
    await tester.ensureVisible(editBtn);
    await tester.pumpAndSettle();
    await tester.tap(editBtn);
    await tester.pumpAndSettle();
    final deleteBtn = find.byKey(const Key('edit_org_delete_venue'));
    await tester.ensureVisible(deleteBtn);
    await tester.pumpAndSettle();
    await tester.tap(deleteBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpAndSettle();
  }

  eachScreenVariant(
    'Delete Organization not-closed list meets accessibility checks',
    (tester, look) async {
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final admin = await createAdminAuth(
        backend: backend,
        clock: clock,
        language: look.language,
      );
      applyLongSingleLanguageName(backend, admin.caller, look);
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: clock,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        connectivity: look.connectivity,
        backend: backend,
        authRepository: admin.auth,
      );
      await openDeleteOrg(tester);
      await look.expectSound(
        tester,
        shows: [m.deleteOrgNotClosedTitle, m.deleteOrgOpenDeskAction],
      );
    },
  );

  eachScreenVariant(
    'Delete Organization sign-in, confirm, pending, unconfirmed and receipt meet checks',
    (tester, look) async {
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final admin = await createAdminAuth(
        backend: backend,
        clock: clock,
        language: look.language,
        authAge: const Duration(seconds: 301),
      );
      applyLongSingleLanguageName(backend, admin.caller, look);
      backend.runDailyReset();
      final hooks = FlakyOrganizationHooks();
      final m = look.messages;
      final longName = look.pick(
        en: 'Al-Salam Specialist Medical Diagnostic and Outpatient Services Center',
        ar: 'مركز السلام التخصصي للتشخيص الطبي وخدمات العيادات الخارجية',
      );
      final word = PaperPassFormat(look.language).identifier('DELETE');

      await pumpDawrApp(
        tester,
        clock: clock,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        connectivity: look.connectivity,
        backend: backend,
        authRepository: admin.auth,
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );

      await openDeleteOrg(tester);
      await look.expectSound(
        tester,
        shows: [m.deleteOrgSignInTitle, m.deleteAccountSignInAction],
      );

      await tester.enterText(find.byType(TextField).first, password);
      await look.tap(tester, m.deleteAccountSignInAction, settles: true);

      await look.expectSound(
        tester,
        shows: [
          m.deleteOrgHeading(longName),
          m.deleteOrgPermanent,
          m.deleteOrgConfirmLabel(word),
          m.deleteOrgConfirmAction,
        ],
        announces: m.deleteOrgSignInDone(word),
      );

      // Submit to pending -> unconfirmed -> receipt.
      final gate = Completer<DeleteOrganizationResult>();
      hooks.onDeleteOrganization = ({required orgId, required confirmPhrase}) =>
          gate.future;
      final confirmField = find.descendant(
        of: find.byKey(const Key('delete_org_confirm_field')),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(confirmField);
      await tester.enterText(confirmField, 'DELETE');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(confirmField).textDirection,
        TextDirection.ltr,
      );

      final confirmBtn = find.byKey(const Key('delete_org_confirm'));
      await tester.ensureVisible(confirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.deleteOrgPending, m.deleteOrgPendingBody],
        announces: m.deleteOrgPending,
      );

      gate.completeError(const ApiFailure(errorCode: 'service_unavailable'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.deleteOrgUnknownTitle, m.deleteOrgCheckAction],
        announces: m.deleteOrgUnknownBody,
      );

      // Confirm deletion on server and check status -> receipt.
      backend.deleteOrganization(
        admin.caller,
        orgId: FakeBackend.primaryOrgId,
        confirmPhrase: 'DELETE',
      );
      final checkBtn = find.byKey(const Key('delete_org_check_status'));
      await tester.ensureVisible(checkBtn);
      await tester.pumpAndSettle();
      await tester.tap(checkBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.orgDeletedTitle(longName),
          m.orgDeletedContinueAction,
          m.orgDeletedDeleteAccountAction,
        ],
        announces: m.orgDeletedBody,
      );
    },
  );

  eachScreenVariant(
    'Removed Staff access-ended banner meets accessibility checks',
    (tester, look) async {
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final admin = await createAdminAuth(
        backend: backend,
        clock: clock,
        language: look.language,
      );
      backend.runDailyReset();
      final staffAuth = FakeAuthRepository(
        clock: clock,
        backend: () => backend,
      );
      addTearDown(staffAuth.dispose);
      await staffAuth.signUpWithEmail(
        email: 'staff@example.com',
        password: password,
      );
      staffAuth.markEmailVerified('staff@example.com');
      await staffAuth.refreshCurrentUser();
      await staffAuth.registerUser(
        role: AccountRole.serviceProvider,
        displayName: 'Youssef Staff',
        language: look.language,
      );
      final staffUid = staffAuth.currentUser!.uid;
      staffAuth.updateMembership(
        staffUid,
        orgId: FakeBackend.primaryOrgId,
        memberRole: MemberRole.staff,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      );
      backend.registerMembership(
        uid: staffUid,
        displayName: 'Youssef Staff',
        orgId: FakeBackend.primaryOrgId,
        isAdmin: false,
        assignedQueueIds: const [FakeBackend.primaryQueueId],
      );
      final m = look.messages;

      await pumpDawrApp(
        tester,
        clock: clock,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        connectivity: look.connectivity,
        backend: backend,
        authRepository: staffAuth,
      );
      backend.deleteOrganization(
        admin.caller,
        orgId: FakeBackend.primaryOrgId,
        confirmPhrase: 'DELETE',
      );
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.providerAccessEndedTitle, m.providerAccessEndedBody],
        announces: m.providerAccessEndedTitle,
      );
    },
  );

  testWidgets(
    'Delete Organization confirmation and receipt render cleanly at tablet width',
    (tester) async {
      final clock = FixedClock(now);
      final backend = FakeBackend(clock: clock);
      addTearDown(backend.close);
      final admin = await createAdminAuth(
        backend: backend,
        clock: clock,
        language: 'en',
      );
      backend.runDailyReset();
      await pumpDawrApp(
        tester,
        clock: clock,
        backend: backend,
        authRepository: admin.auth,
        viewport: const Size(840, 1180),
      );
      await openDeleteOrg(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('delete_org_confirm_field')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      final confirmField = find.descendant(
        of: find.byKey(const Key('delete_org_confirm_field')),
        matching: find.byType(TextField),
      );
      await tester.enterText(confirmField, 'DELETE');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete_org_confirm')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('dawr_organization_deleted')),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    },
  );
}
