import 'package:dawr/core/data/fake_backend.dart';
import 'package:dawr/core/domain/caller_identity.dart';
import 'package:dawr/core/domain/field_patch.dart';
import 'package:dawr/core/domain/live_snapshot.dart';
import 'package:dawr/core/domain/organization_models.dart';
import 'package:dawr/core/domain/ticket_models.dart';
import 'package:dawr/features/organization/domain/organization_repository.dart';

/// In-memory [OrganizationRepository] bound to one signed-in [CallerIdentity].
final class FakeOrganizationRepository implements OrganizationRepository {
  FakeOrganizationRepository({required this._backend, required this._caller});

  final FakeBackend _backend;
  final CallerIdentity _caller;

  @override
  Future<Organization> createOrganization({
    required String requestId,
    String? nameAr,
    String? nameEn,
    required OrganizationCategory category,
  }) async => _backend.createOrganization(
    _caller,
    requestId: requestId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<Organization> updateOrganization({
    required String orgId,
    FieldPatch<String?> nameAr = const FieldPatch.keep(),
    FieldPatch<String?> nameEn = const FieldPatch.keep(),
    OrganizationCategory? category,
  }) async => _backend.updateOrganization(
    _caller,
    orgId: orgId,
    nameAr: nameAr,
    nameEn: nameEn,
    category: category,
  );

  @override
  Future<DeleteOrganizationResult> deleteOrganization({
    required String orgId,
    required String confirmPhrase,
  }) async => _backend.deleteOrganization(
    _caller,
    orgId: orgId,
    confirmPhrase: confirmPhrase,
  );

  @override
  Future<CreateStaffInviteResult> createStaffInvite({
    required String requestId,
    required String orgId,
    required List<String> assignedQueueIds,
    String? email,
  }) async => _backend.createStaffInvite(
    _caller,
    requestId: requestId,
    orgId: orgId,
    assignedQueueIds: assignedQueueIds,
    email: email,
  );

  @override
  Future<void> revokeStaffInvite({
    required String orgId,
    required String inviteId,
  }) async =>
      _backend.revokeStaffInvite(_caller, orgId: orgId, inviteId: inviteId);

  @override
  Future<RedeemStaffInviteResult> redeemStaffInvite(String inviteCode) async =>
      _backend.redeemStaffInvite(_caller, inviteCode);

  @override
  Future<StaffMember> assignStaffQueues({
    required String orgId,
    required String staffUid,
    required List<String> assignedQueueIds,
  }) async => _backend.assignStaffQueues(
    _caller,
    orgId: orgId,
    staffUid: staffUid,
    assignedQueueIds: assignedQueueIds,
  );

  @override
  Future<void> removeStaffMember({
    required String orgId,
    required String staffUid,
  }) async =>
      _backend.removeStaffMember(_caller, orgId: orgId, staffUid: staffUid);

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
  }) async => _backend.createQueue(
    _caller,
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
  }) async => _backend.updateQueueConfig(
    _caller,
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
  }) async =>
      _backend.regenerateQueueCode(_caller, orgId: orgId, queueId: queueId);

  @override
  Future<ArchiveQueueResult> archiveQueue({
    required String orgId,
    required String queueId,
  }) async => _backend.archiveQueue(_caller, orgId: orgId, queueId: queueId);

  @override
  Stream<LiveSnapshot<OrganizationAndQueues>> watchOrganizationAndQueues(
    String orgId, {
    bool includeArchived = false,
  }) => _backend
      .watchOrganizationAndQueues(
        _caller,
        orgId,
        includeArchived: includeArchived,
      )
      .map(LiveSnapshot.server);

  @override
  Stream<LiveSnapshot<OrganizationTeam>> watchOrganizationTeam(String orgId) =>
      _backend.watchOrganizationTeam(_caller, orgId).map(LiveSnapshot.server);
}
