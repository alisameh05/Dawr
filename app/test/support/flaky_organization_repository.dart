import 'package:dawr/core/core.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/features/organization/organization.dart';

/// Recorded API-05 call so tests can verify only changed fields were sent.
final class UpdateOrganizationCall {
  const UpdateOrganizationCall({
    required this.orgId,
    required this.nameAr,
    required this.nameEn,
    required this.category,
  });

  final String orgId;
  final FieldPatch<String?> nameAr;
  final FieldPatch<String?> nameEn;
  final OrganizationCategory? category;
}

/// Recorded API-06 call so tests can inspect deletion requests.
final class DeleteOrganizationCall {
  const DeleteOrganizationCall({
    required this.orgId,
    required this.confirmPhrase,
  });

  final String orgId;
  final String confirmPhrase;
}

/// Shared hooks across provider rebuilds (for example when
/// `SessionProviderNeedsOrg` transitions to `SessionStaff` after joining).
final class FlakyOrganizationHooks {
  final List<String> redeemedCodes = [];
  final List<String> createRequestIds = [];
  final List<UpdateOrganizationCall> updateCalls = [];
  final List<DeleteOrganizationCall> deleteCalls = [];
  Future<RedeemStaffInviteResult> Function(String code)? onRedeem;
  Future<Organization> Function({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  })?
  onCreateOrganization;
  Future<Organization> Function({
    required String orgId,
    FieldPatch<String?> nameAr,
    FieldPatch<String?> nameEn,
    OrganizationCategory? category,
  })?
  onUpdateOrganization;
  Future<DeleteOrganizationResult> Function({
    required String orgId,
    required String confirmPhrase,
  })?
  onDeleteOrganization;
  bool failNextQueuesStream = false;
  bool failNextTeamStream = false;
  Stream<LiveSnapshot<OrganizationAndQueues>> Function(
    String orgId,
    bool includeArchived,
    Stream<LiveSnapshot<OrganizationAndQueues>> Function() next,
  )?
  onWatchOrganizationAndQueues;
}

/// Wraps an [OrganizationRepository] so app-seam tests can inject delays,
/// refusals, and unconfirmed outcomes on `redeemStaffInvite` and stream errors
/// on `watchOrganizationAndQueues`.
final class FlakyOrganizationRepository implements OrganizationRepository {
  FlakyOrganizationRepository(this.inner, this.hooks);

  final OrganizationRepository inner;
  final FlakyOrganizationHooks hooks;

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) {
    hooks.redeemedCodes.add(inviteCode);
    final hook = hooks.onRedeem;
    if (hook != null) return hook(inviteCode);
    return inner.redeemStaffInvite(inviteCode);
  }

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) {
    if (hooks.failNextQueuesStream) {
      hooks.failNextQueuesStream = false;
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    final hook = hooks.onWatchOrganizationAndQueues;
    if (hook != null) {
      return hook(
        orgId,
        includeArchived,
        () => inner.watchOrganizationAndQueues(
          orgId,
          includeArchived: includeArchived,
        ),
      );
    }
    return inner.watchOrganizationAndQueues(
      orgId,
      includeArchived: includeArchived,
    );
  }

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) {
    hooks.createRequestIds.add(requestId);
    final hook = hooks.onCreateOrganization;
    if (hook != null) {
      return hook(
        requestId: requestId,
        nameAr: nameAr,
        nameEn: nameEn,
        category: category,
      );
    }
    return inner.createOrganization(
      requestId: requestId,
      nameAr: nameAr,
      nameEn: nameEn,
      category: category,
    );
  }

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) {
    hooks.updateCalls.add(
      UpdateOrganizationCall(
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        category: category,
      ),
    );
    final hook = hooks.onUpdateOrganization;
    if (hook != null) {
      return hook(
        orgId: orgId,
        nameAr: nameAr,
        nameEn: nameEn,
        category: category,
      );
    }
    return inner.updateOrganization(
      orgId: orgId,
      nameAr: nameAr,
      nameEn: nameEn,
      category: category,
    );
  }

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) {
    hooks.deleteCalls.add(
      DeleteOrganizationCall(orgId: orgId, confirmPhrase: confirmPhrase),
    );
    final hook = hooks.onDeleteOrganization;
    if (hook != null) {
      return hook(orgId: orgId, confirmPhrase: confirmPhrase);
    }
    return inner.deleteOrganization(orgId: orgId, confirmPhrase: confirmPhrase);
  }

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
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) => inner.revokeStaffInvite(orgId: orgId, inviteId: inviteId);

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
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) => inner.removeStaffMember(orgId: orgId, staffUid: staffUid);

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
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) => inner.archiveQueue(orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) {
    if (hooks.failNextTeamStream) {
      hooks.failNextTeamStream = false;
      return Stream.error(const ApiFailure(errorCode: 'service_unavailable'));
    }
    return inner.watchOrganizationTeam(orgId);
  }
}
