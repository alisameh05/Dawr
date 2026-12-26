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
    'Queue directory, create form, review, and edit screen meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = adminAuth(language: look.language);
      final m = look.messages;

      await look.pump(tester, backend: backend, authRepository: auth);
      await look.tap(tester, m.adminManageQueuesAction, settles: true);

      await look.expectSound(
        tester,
        shows: [
          m.queueDirectoryTitle,
          look.pick(en: 'Certificates Window', ar: 'شباك الشهادات'),
        ],
      );

      // Open New Queue form.
      await look.tap(tester, m.adminAddQueueAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.queueNewTitle,
          m.queueEditorNamesHeading,
          m.queueEditorRulesHeading,
        ],
      );

      // Fill and open Create review.
      final nameKey = look.language == 'ar'
          ? const Key('queue_field_name_ar')
          : const Key('queue_field_name_en');
      await tester.enterText(
        find.descendant(
          of: find.byKey(nameKey),
          matching: find.byType(TextField),
        ),
        look.pick(en: 'Dental Desk', ar: 'عيادة الأسنان'),
      );
      await tester.pumpAndSettle();
      await look.tap(tester, m.queueEditorReviewCreateAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.queueReviewCreateTitle, m.queueReviewStartsClosedNote],
      );

      // Confirm creation -> returns to directory with single live announcement.
      await look.tap(tester, m.queueEditorConfirmCreateAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.queueDirectoryTitle],
        announces: m.queueDirectoryCreatedBanner(
          look.pick(en: 'Dental Desk', ar: 'عيادة الأسنان'),
        ),
      );

      // Open existing Open Queue edit screen.
      final openRow = find.byKey(
        const Key('directory_queue_row_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(openRow);
      await tester.pumpAndSettle();
      await tester.tap(openRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [m.queueEditTitle, m.queueEditorPrefixLockedReason],
      );

      // Edit a rule on the Open Queue and check the Edit Review screen.
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('queue_field_grace')),
          matching: find.byType(TextField),
        ),
        '4',
      );
      await tester.pumpAndSettle();
      await look.tap(tester, m.queueEditorReviewChangesAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.queueReviewEditTitle, m.queueReviewLiveImpactNote],
      );
    },
  );

  testWidgets(
    'long and single-language venue names on tablet width meet accessibility checks',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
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
        nameAr: null, // Single-language venue name!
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
        initialLocation: AppRoutes.adminQueues,
      );

      expect(find.byKey(const Key('queue_directory_screen')), findsOneWidget);
      expect(
        find.text(
          'Alexandria Metropolitan Specialized Outpatient Medical Center',
        ),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );
}
