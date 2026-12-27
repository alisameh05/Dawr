import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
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

  FakeAuthRepository adminAuth({required String language}) =>
      FakeAuthRepository(
        clock: FixedClock(now),
        initialUser: AuthUser(
          uid: FakeBackend.primaryAdminUid,
          email: '${FakeBackend.primaryAdminUid}@example.com',
          emailVerified: true,
          lastAuthAt: now,
        ),
        initialProfile: UserAccount(
          uid: FakeBackend.primaryAdminUid,
          role: AccountRole.serviceProvider,
          displayName: 'Tariq Admin',
          language: language,
          orgId: FakeBackend.primaryOrgId,
          memberRole: MemberRole.admin,
          assignedQueueIds: const [],
          hasFcmToken: false,
          createdAt: now,
          updatedAt: now,
        ),
      );

  eachScreenVariant(
    'Edit Organization form, summary, and unconfirmed states meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final hooks = FlakyOrganizationHooks();
      final m = look.messages;

      // Single-language long venue name in the active language.
      final longName = look.pick(
        en: 'Al-Salam Specialist Medical Diagnostic and Outpatient Services Center',
        ar: 'مركز السلام التخصصي للتشخيص الطبي وخدمات العيادات الخارجية',
      );
      backend.updateOrganization(
        CallerIdentity(
          uid: FakeBackend.primaryAdminUid,
          role: CallerRole.serviceProvider,
          displayName: 'Tariq Admin',
          emailVerified: true,
          lastAuthAt: now,
        ),
        orgId: FakeBackend.primaryOrgId,
        nameAr: look.language == 'ar'
            ? FieldPatch.set(longName)
            : const FieldPatch.set(null),
        nameEn: look.language == 'en'
            ? FieldPatch.set(longName)
            : const FieldPatch.set(null),
      );

      await pumpDawrApp(
        tester,
        locales: [Locale(look.language)],
        brightness: look.brightness,
        textScale: look.textScale,
        connectivity: look.connectivity,
        backend: backend,
        authRepository: adminAuth(language: look.language),
        organizationRepositoryFor: (ref) => FlakyOrganizationRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
          hooks,
        ),
      );

      // Overview shows Edit venue button.
      await look.expectSound(tester, shows: [longName, m.adminEditVenueAction]);

      // Navigate to Edit venue (reduced-motion settles cleanly).
      final editBtn = find.byKey(const Key('admin_overview_edit_venue'));
      await tester.ensureVisible(editBtn);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.editOrgTitle,
          m.createOrgNameArLabel,
          m.createOrgNameEnLabel,
          m.createOrgCategoryLabel,
          m.editOrgNoChangesNote,
          m.editOrgReviewAction,
        ],
      );

      // Clear the single filled name -> inline error announced once.
      final activeNameKey = look.language == 'ar'
          ? const Key('edit_org_name_ar')
          : const Key('edit_org_name_en');
      await tester.enterText(
        find.descendant(
          of: find.byKey(activeNameKey),
          matching: find.byType(TextField),
        ),
        '',
      );
      await tester.pumpAndSettle();
      final reviewBtn = find.byKey(const Key('edit_org_review'));
      await tester.ensureVisible(reviewBtn);
      await tester.pumpAndSettle();
      await tester.tap(reviewBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.createOrgErrorBothNamesEmpty],
        announces: m.createOrgErrorBothNamesEmpty,
      );

      // Fill a new long name and review changes.
      final updatedName = look.pick(
        en: 'Al-Salam Medical Center Main Outpatient Diagnostic Department Unit',
        ar: 'مركز السلام الطبي القسم الرئيسي للتشخيص وخدمات العيادات الخارجية',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(activeNameKey),
          matching: find.byType(TextField),
        ),
        updatedName,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(reviewBtn);
      await tester.pumpAndSettle();
      await tester.tap(reviewBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.editOrgReviewTitle,
          m.editOrgUpdatedBadge,
          m.editOrgBeforeLabel,
          m.editOrgAfterLabel,
          m.editOrgSaveAction,
          m.editOrgBackToEditAction,
        ],
      );

      // Unconfirmed state announces once.
      hooks.onUpdateOrganization = ({
        required orgId,
        nameAr = const FieldPatch.keep(),
        nameEn = const FieldPatch.keep(),
        category,
      }) async => throw const ApiFailure(errorCode: 'service_unavailable');
      final saveBtn = find.byKey(const Key('edit_org_save'));
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.editOrgUncertainTitle,
          m.editOrgUncertainBody,
          m.editOrgCheckLiveAction,
        ],
        announces: '${m.editOrgUncertainTitle}\n${m.editOrgUncertainBody}',
      );
    },
  );

  for (final language in ['en', 'ar']) {
    testWidgets(
      'Edit Organization form and summary fit on tablet width ($language)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final backend = FakeBackend(clock: FixedClock(now));
        await pumpDawrApp(
          tester,
          locales: [Locale(language)],
          backend: backend,
          authRepository: adminAuth(language: language),
        );

        final editBtn = find.byKey(const Key('admin_overview_edit_venue'));
        await tester.ensureVisible(editBtn);
        await tester.tap(editBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('edit_org_form')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));

        await tester.enterText(
          find.descendant(
            of: find.byKey(
              language == 'ar'
                  ? const Key('edit_org_name_ar')
                  : const Key('edit_org_name_en'),
            ),
            matching: find.byType(TextField),
          ),
          language == 'ar'
              ? 'مركز الهندسة بالمنصورة'
              : 'Tablet Engineering Center',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('edit_org_review')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('edit_org_review_view')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      },
    );
  }
}
