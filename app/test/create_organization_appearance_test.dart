import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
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
  final now = DateTime.utc(2026, 12, 26, 12);
  const providerUid = 'prov_look_1';

  FakeAuthRepository providerAuth({
    required String language,
    String? orgId,
    MemberRole? memberRole,
  }) => FakeAuthRepository(
    clock: FixedClock(now),
    initialUser: AuthUser(
      uid: providerUid,
      email: '$providerUid@example.com',
      emailVerified: true,
      lastAuthAt: now,
    ),
    initialProfile: UserAccount(
      uid: providerUid,
      role: AccountRole.serviceProvider,
      displayName: 'Tariq Provider',
      language: language,
      orgId: orgId,
      memberRole: memberRole,
      assignedQueueIds: const [],
      hasFcmToken: false,
      createdAt: now,
      updatedAt: now,
    ),
  );

  eachScreenVariant(
    'Provider entry, Create Organization states, and first Queue setup meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();
      final m = look.messages;

      await look.pump(
        tester,
        backend: backend,
        authRepository: providerAuth(language: look.language),
      );
      await look.expectSound(
        tester,
        shows: [
          m.providerOnboardingTitle,
          m.createOrganizationAction,
          m.redeemInviteAction,
        ],
      );

      // Navigate to Create Organization form (empty).
      final createEntry = find.byKey(const Key('provider_create_org_action'));
      await tester.ensureVisible(createEntry);
      await tester.pumpAndSettle();
      await tester.tap(createEntry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.createOrgTitle,
          m.createOrgNameArLabel,
          m.createOrgNameEnLabel,
          m.createOrgCategoryLabel,
          m.createOrgSubmitAction,
        ],
      );

      // Invalid state -> errors next to fields, one focused announcement.
      final submitButton = find.byKey(const Key('create_org_submit'));
      await tester.ensureVisible(submitButton);
      await tester.pumpAndSettle();
      await tester.tap(submitButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [
          m.createOrgErrorBothNamesEmpty,
          m.createOrgErrorCategoryRequired,
        ],
        announces: m.createOrgErrorBothNamesEmpty,
      );

      // Open Category picker sheet.
      final categoryField = find.byKey(const Key('create_org_category'));
      await tester.ensureVisible(categoryField);
      await tester.pumpAndSettle();
      await tester.tap(categoryField);
      await tester.pumpAndSettle();
      await look.expectSound(
        tester,
        shows: [
          m.createOrgCategorySheetTitle,
          m.orgCategoryUniversityOffice,
          m.orgCategoryClinic,
          m.orgCategoryBarbershop,
          m.orgCategoryServiceCenter,
          m.orgCategoryOther,
          m.createOrgCategoryDone,
        ],
      );

      await tester.tap(find.byKey(const Key('org_category_option_clinic')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('create_org_category_done')));
      await tester.pumpAndSettle();

      // Long single-language venue name -> submit -> first Queue setup checklist.
      final longName = look.pick(
        en: 'Al-Salam Specialist Medical Diagnostic and Outpatient Services Center',
        ar: 'مركز السلام التخصصي للتشخيص الطبي وخدمات العيادات الخارجية',
      );
      final nameKey = look.language == 'ar'
          ? const Key('create_org_name_ar')
          : const Key('create_org_name_en');
      await tester.enterText(
        find.descendant(
          of: find.byKey(nameKey),
          matching: find.byType(TextField),
        ),
        longName,
      );
      await tester.pumpAndSettle();
      final submitAfterFill = find.byKey(const Key('create_org_submit'));
      await tester.ensureVisible(submitAfterFill);
      await tester.pumpAndSettle();
      await tester.tap(submitAfterFill);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.setupAdminBadge,
          m.setupVenueHeading(longName),
          m.setupStepCreateVenue,
          m.setupStepFirstQueueTitle,
          m.setupStepFirstQueueAction,
          m.setupStepCodes,
          m.setupStepPoster,
          m.setupStepInviteStaff,
        ],
      );

      // Check unconfirmed and already-member states in a fresh provider session.
      await tester.pumpWidget(const SizedBox.shrink());
      hooks.onCreateOrganization = ({
        required requestId,
        nameAr,
        nameEn,
        required category,
      }) async => throw const ApiFailure(errorCode: 'service_unavailable');
      await pumpDawrApp(
        tester,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        connectivity: look.connectivity,
        backend: FakeBackend(clock: FixedClock(now)),
        authRepository: providerAuth(language: look.language),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );
      final secondEntry = find.byKey(const Key('provider_create_org_action'));
      await tester.ensureVisible(secondEntry);
      await tester.pumpAndSettle();
      await tester.tap(secondEntry);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byKey(nameKey),
          matching: find.byType(TextField),
        ),
        look.pick(en: 'Nile Clinic', ar: 'عيادة النيل'),
      );
      await tester.pumpAndSettle();
      final secondCategory = find.byKey(const Key('create_org_category'));
      await tester.ensureVisible(secondCategory);
      await tester.pumpAndSettle();
      await tester.tap(secondCategory);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('org_category_option_clinic')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('create_org_category_done')));
      await tester.pumpAndSettle();
      final secondSubmit = find.byKey(const Key('create_org_submit'));
      await tester.ensureVisible(secondSubmit);
      await tester.pumpAndSettle();
      await tester.tap(secondSubmit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.createOrgUnconfirmedStatus, m.createOrgTryAgainAction],
        announces: m.createOrgUnconfirmedStatus,
      );

      // Already member state.
      hooks.onCreateOrganization = ({
        required requestId,
        nameAr,
        nameEn,
        required category,
      }) async => throw const ApiFailure(errorCode: 'already_in_organization');
      await look.tap(tester, m.createOrgTryAgainAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.createOrgAlreadyMemberTitle,
          m.createOrgAlreadyMemberBody,
          m.createOrgReturnToWorkspace,
        ],
        announces: m.createOrgAlreadyMemberTitle,
      );
    },
  );

  testWidgets('Create Organization and setup checklist fit on tablet width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = FakeBackend(clock: FixedClock(now));
    await pumpDawrApp(
      tester,
      backend: backend,
      authRepository: providerAuth(language: 'en'),
    );
    await tester.tap(find.byKey(const Key('provider_create_org_action')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('create_org_name_en')),
        matching: find.byType(TextField),
      ),
      'Tablet Medical Center',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create_org_category')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('org_category_option_clinic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create_org_category_done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('create_org_submit')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('setup_checklist')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
