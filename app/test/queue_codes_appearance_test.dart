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
    'Queue codes ready, replace warning, and replaced states meet accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
      final auth = adminAuth(language: look.language);
      final m = look.messages;
      final format = PaperPassFormat(look.language);
      final oldCode = FakeBackend.primaryCode;

      await look.pump(tester, backend: backend, authRepository: auth);
      await look.tap(tester, m.adminManageQueuesAction, settles: true);
      final primaryCodes = find.byKey(
        const Key('directory_queue_codes_${FakeBackend.primaryQueueId}'),
      );
      await tester.ensureVisible(primaryCodes);
      await tester.pumpAndSettle();
      await tester.tap(primaryCodes);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpAndSettle();

      await look.expectSound(
        tester,
        shows: [
          m.queueCodesTitle,
          m.queueCodesActiveBadge,
          m.queueCodesSaveQrAction,
          m.queueCodesReplaceAction,
        ],
      );

      // Open replace confirmation sheet.
      await look.tap(tester, m.queueCodesReplaceAction, settles: true);
      await look.expectSound(
        tester,
        shows: [
          m.queueCodesReplaceKeepTickets,
          m.queueCodesReplaceConfirmAction,
        ],
      );

      // Confirm replacement -> single live announcement with old code invalidated.
      await look.tap(tester, m.queueCodesReplaceConfirmAction, settles: true);
      await look.expectSound(
        tester,
        shows: [m.queueCodesReplacedReminder, m.queueCodesSaveQrAction],
        announces: m.queueCodesReplacedStatus(format.identifier(oldCode)),
      );
    },
  );

  eachScreenVariant(
    'unconfirmed replacement screen meets accessibility checks',
    (tester, look) async {
      final backend = FakeBackend(clock: FixedClock(now));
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
        initialLocation: AppRoutes.adminQueueCodes(FakeBackend.primaryQueueId),
        organizationRepositoryFor: (ref) => _FailingRegenerateRepository(
          FakeOrganizationRepository(
            backend: ref.watch(fakeBackendProvider),
            caller: ref.watch(providerCallerProvider)!,
          ),
        ),
      );

      await look.tap(tester, m.queueCodesReplaceAction, settles: true);
      await look.tap(tester, m.queueCodesReplaceConfirmAction, settles: true);

      await look.expectSound(
        tester,
        shows: [
          m.queueCodesUncertainTitle,
          m.queueCodesHiddenPlaceholder,
          m.queueCodesCheckCurrentAction,
        ],
        announces:
            '${m.queueCodesUncertainTitle}\n${m.queueCodesUncertainBody}',
      );
    },
  );

  testWidgets(
    'long and single-language venue name on tablet width in Arabic dark 2x meets accessibility checks',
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
        nameAr: null,
        category: OrganizationCategory.clinic,
      );
      final queue = backend.createQueue(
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
        initialLocation: AppRoutes.adminQueueCodes(queue.queueId),
      );

      expect(find.byKey(const Key('queue_codes_screen')), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(tester.takeException(), isNull);
    },
  );
}

final class _FailingRegenerateRepository implements OrganizationRepository {
  _FailingRegenerateRepository(this.inner);

  final OrganizationRepository inner;

  @override
  Future<RegenerateQueueCodeResult> regenerateQueueCode({
    required String orgId,
    required String queueId,
  }) async => throw const ApiFailure(errorCode: 'service_unavailable');

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => inner.archiveQueue(orgId: orgId, queueId: queueId);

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
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) =>
      inner.watchOrganizationAndQueues(orgId, includeArchived: includeArchived);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      inner.watchOrganizationTeam(orgId);
}
