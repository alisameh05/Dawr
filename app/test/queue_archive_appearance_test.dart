import 'package:dawr/core/core.dart';
import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/queue_ops_models.dart';
import 'package:dawr/core/presentation/fake_backend_provider.dart';
import 'package:dawr/features/auth/auth.dart';
import 'package:dawr/features/organization/data/fake_organization_repository.dart';
import 'package:dawr/features/organization/organization.dart';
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

  eachScreenVariant(
    'directory full card, archive confirmation, and archived summary meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = adminAuth(language: look.language);
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      final labName = look.pick(en: 'Lab', ar: 'المعمل');

      final lab = backend.createQueue(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000201',
        orgId: FakeBackend.primaryOrgId,
        nameEn: 'Lab',
        nameAr: 'المعمل',
        prefix: 'L',
      );
      final pharmacy = backend.createQueue(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000202',
        orgId: FakeBackend.primaryOrgId,
        nameEn: 'Pharmacy',
        nameAr: 'الصيدلية',
        prefix: 'P',
      );
      final billing = backend.createQueue(
        adminCaller(),
        requestId: '00000000-0000-4000-8000-000000000203',
        orgId: FakeBackend.primaryOrgId,
        nameEn: 'Billing',
        nameAr: 'الفواتير',
        prefix: 'B',
      );
      for (final q in [pharmacy, billing]) {
        backend.transitionQueueStatus(
          adminCaller(),
          orgId: FakeBackend.primaryOrgId,
          queueId: q.queueId,
          action: QueueTransitionAction.open,
        );
      }

      await look.pump(tester, backend: backend, authRepository: auth);
      await look.tap(tester, m.adminManageQueuesAction, settles: true);

      await look.expectSound(
        tester,
        shows: [
          m.queueDirectoryLimitClosedSingle(labName),
          m.queueDirectoryArchivedHeading,
          look.pick(en: 'Legacy Desk', ar: 'شباك قديم'),
        ],
      );

      // Open archive confirmation from the at-limit card.
      await look.tap(
        tester,
        m.queueDirectoryReviewArchiveAction(labName),
        settles: true,
      );
      await look.expectSound(
        tester,
        shows: [
          m.queueArchiveTitle,
          m.queueArchiveHeading(labName),
          m.queueArchiveSlotsChange(
            format.count(5),
            format.count(4),
            format.count(5),
          ),
          m.queueArchiveFreedSlot,
          m.queueArchiveDeadCodes,
          m.queueArchiveKeptHistory,
        ],
      );

      // Confirm archive -> directory updates with single live announcement.
      await look.tap(
        tester,
        m.queueArchiveConfirmAction(labName),
        settles: true,
      );
      await look.expectSound(
        tester,
        shows: [
          m.queueDirectoryTitle,
          m.queueDirectoryActiveCount(format.count(4), format.count(5)),
        ],
        announces: m.queueDirectoryArchivedBanner(labName),
      );

      // Open the newly archived Queue's read-only summary.
      final archivedRow = find.byKey(
        Key('directory_archived_queue_row_${lab.queueId}'),
      );
      await tester.ensureVisible(archivedRow);
      await tester.pumpAndSettle();
      await tester.tap(archivedRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.queueArchivedReadOnlyBadge,
          m.queueArchivedCodesHeading,
          m.queueArchivedHistoryNote,
        ],
      );
    },
  );

  eachScreenVariant('reopened archive race state meets accessibility checks', (
    tester,
    look,
  ) async {
    final backend = FakeBackend(clock: FixedClock(now));
    final auth = adminAuth(language: look.language);
    final m = look.messages;
    final labName = look.pick(en: 'Lab', ar: 'المعمل');
    final lab = backend.createQueue(
      adminCaller(),
      requestId: '00000000-0000-4000-8000-000000000211',
      orgId: FakeBackend.primaryOrgId,
      nameEn: 'Lab',
      nameAr: 'المعمل',
      prefix: 'L',
    );

    await pumpDawrApp(
      tester,
      backend: backend,
      authRepository: auth,
      connectivity: look.connectivity,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
    );

    backend.transitionQueueStatus(
      adminCaller(),
      orgId: FakeBackend.primaryOrgId,
      queueId: lab.queueId,
      action: QueueTransitionAction.open,
    );
    await tester.pumpAndSettle();

    await look.expectSound(
      tester,
      shows: [
        m.queueArchiveBlockedTitle,
        m.queueArchiveReopenedTitle(labName),
        m.queueArchiveReopenedBody,
        m.queueStatusOpen,
      ],
      announces:
          '${m.queueArchiveReopenedTitle(labName)}\n${m.queueArchiveReopenedBody}',
    );
  });

  eachScreenVariant('unconfirmed archive state meets accessibility checks', (
    tester,
    look,
  ) async {
    final backend = FakeBackend(clock: FixedClock(now));
    final auth = adminAuth(language: look.language);
    final m = look.messages;
    final labName = look.pick(en: 'Lab', ar: 'المعمل');
    final lab = backend.createQueue(
      adminCaller(),
      requestId: '00000000-0000-4000-8000-000000000221',
      orgId: FakeBackend.primaryOrgId,
      nameEn: 'Lab',
      nameAr: 'المعمل',
      prefix: 'L',
    );

    await pumpDawrApp(
      tester,
      backend: backend,
      authRepository: auth,
      connectivity: look.connectivity,
      locales: [Locale(look.language)],
      brightness: look.brightness,
      textScale: look.textScale,
      initialLocation: AppRoutes.adminQueueArchive(lab.queueId),
      organizationRepositoryFor: (ref) => _FailingArchiveRepository(
        FakeOrganizationRepository(
          backend: ref.watch(fakeBackendProvider),
          caller: ref.watch(providerCallerProvider)!,
        ),
      ),
    );

    await look.tap(tester, m.queueArchiveConfirmAction(labName), settles: true);
    await look.expectSound(
      tester,
      shows: [m.queueArchiveUncertainTitle, m.queueArchiveCheckLiveAction],
      announces:
          '${m.queueArchiveUncertainTitle}\n${m.queueArchiveUncertainBody(labName)}',
    );
  });

  testWidgets(
    'long single-language venue name on tablet width in Arabic dark 2x meets accessibility checks',
    (tester) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final caller = adminCaller('long_archive_admin');
      final longOrg = backend.createOrganization(
        caller,
        requestId: '00000000-0000-4000-8000-000000000299',
        nameEn: 'Alexandria Metropolitan Specialized Outpatient Medical Center',
        nameAr: null,
        category: OrganizationCategory.clinic,
      );
      final queue = backend.createQueue(
        caller,
        requestId: '00000000-0000-4000-8000-000000000300',
        orgId: longOrg.orgId,
        nameEn: 'General Reception and Rapid Patient Triage Window',
        nameAr: null,
        prefix: 'A',
      );
      final auth = adminAuth(
        language: 'ar',
        uid: 'long_archive_admin',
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
        initialLocation: AppRoutes.adminQueueArchive(queue.queueId),
      );

      expect(find.byKey(const Key('queue_archive_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      // Reopened race state at tablet width with long single-language name.
      backend.transitionQueueStatus(
        caller,
        orgId: longOrg.orgId,
        queueId: queue.queueId,
        action: QueueTransitionAction.open,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('queue_archive_blocked')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      // Unconfirmed state at tablet width with long single-language name.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      backend.transitionQueueStatus(
        caller,
        orgId: longOrg.orgId,
        queueId: queue.queueId,
        action: QueueTransitionAction.closeCancel,
      );
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminQueueArchive(queue.queueId),
        organizationRepositoryFor: (ref) => _FailingArchiveRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
        ),
      );
      await tester.ensureVisible(
        find.byKey(const Key('queue_archive_confirm')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('queue_archive_confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('queue_archive_uncertain')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      // Editor screen with archive entry card at tablet width.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminQueueEdit(queue.queueId),
      );
      expect(
        find.byKey(const Key('queue_editor_archive_card')),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      // Directory with at-limit card and archived section at tablet width.
      final archivedCopy = backend.createQueue(
        caller,
        requestId: '00000000-0000-4000-8000-000000000320',
        orgId: longOrg.orgId,
        nameEn: 'Archived Long Single Language Service Desk',
        nameAr: null,
        prefix: 'Z',
      );
      backend.archiveQueue(
        caller,
        orgId: longOrg.orgId,
        queueId: archivedCopy.queueId,
      );
      for (var i = 0; i < 4; i++) {
        backend.createQueue(
          caller,
          requestId:
              '00000000-0000-4000-8000-${(310 + i).toString().padLeft(12, '0')}',
          orgId: longOrg.orgId,
          nameEn: 'Extra Service Window $i',
          nameAr: null,
          prefix: String.fromCharCode(66 + i),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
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
      expect(
        find.byKey(const Key('queue_directory_archived_section')),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpDawrApp(
        tester,
        backend: backend,
        authRepository: auth,
        locales: const [Locale('ar')],
        brightness: Brightness.dark,
        textScale: 2,
        viewport: const Size(840, 1180),
        initialLocation: AppRoutes.adminQueueArchived(archivedCopy.queueId),
      );
      expect(find.byKey(const Key('queue_archived_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );
}

final class _FailingArchiveRepository implements OrganizationRepository {
  _FailingArchiveRepository(this.inner);

  final OrganizationRepository inner;

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) async => throw const ApiFailure(errorCode: 'service_unavailable');

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      inner.watchOrganizationAndQueues(orgId, includeArchived: includeArchived);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) => inner.assignStaffQueues(
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) => inner.createOrganization(
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> createQueue({
    required String requestId,
    required String orgId,
    String? nameAr,
    String? nameEn,
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    int? capacityCap,
  }) => inner.createQueue(
    requestId: requestId,
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) => inner.createStaffInvite(
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) => inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) =>
      inner.redeemStaffInvite(inviteCode);

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) => inner.updateOrganization(
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<QueueConfig> updateQueueConfig({
    required String orgId,
    required String queueId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    String? prefix,
    int? defaultServiceMinutes,
    int? alertThreshold,
    int? graceTimerMinutes,
    FieldPatch<int?> capacityCap = const FieldPatch.keep(),
  }) => inner.updateQueueConfig(
    orgId: orgId,
    queueId: queueId,
    nameAr: nameAr,
    nameEn: nameEn,
    prefix: prefix,
    defaultServiceMinutes: defaultServiceMinutes,
    alertThreshold: alertThreshold,
    graceTimerMinutes: graceTimerMinutes,
    capacityCap: capacityCap,
  );

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) => inner.regenerateQueueCode(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}
